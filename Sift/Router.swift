import Foundation

/// What the web view should do with a URL.
enum RouteDecision: Equatable {
    /// Load it.
    case allow
    /// Load this URL instead (replaces the history entry for in-page changes).
    case redirect(URL)
    /// The URL belongs to another app that is turned on: open it in that tab.
    case switchTab(SiteID, URL)
    /// Not one of the apps that are on: hand it to Safari.
    case openExternal(URL)
    /// Drop it (for example `instagram://` links that would open the native app).
    case block
}

/// What the tab saw before this URL.
struct RouteContext: Equatable {
    /// The last URL this tab allowed. `nil` before the first page load.
    var previous: URL?
    /// True when the URL arrived from outside the tab (a link shared in the other tab).
    var fromSharedLink: Bool

    init(previous: URL? = nil, fromSharedLink: Bool = false) {
        self.previous = previous
        self.fromSharedLink = fromSharedLink
    }
}

/// The switches and the following-only clip list a decision depends on.
struct RoutePolicy: Equatable {
    var features: Features
    /// Clips from people you follow, for the tab's site.
    var clips: ClipList
    /// Your own Instagram username, once known. Your own profile always opens.
    var me: String?

    init(features: Features = .strict, clips: ClipList = ClipList(), me: String? = nil) {
        self.features = features
        self.clips = clips
        self.me = me
    }
}

/// All URL policy lives here, so it can be unit-tested without a web view.
///
/// Instagram: DMs, profiles, single posts, search and settings only.
/// Reels and stories open only from DMs, and never chain into the next one.
///
/// YouTube: Subscriptions, search, channels, watch pages and settings.
/// Home, Shorts and trending feeds go to Subscriptions.
///
/// Every other site is decided by `generic`, from the routes in its `SiteSpec`.
enum Router {
    static let instagramInbox = URL(string: "https://www.instagram.com/direct/inbox/")!
    static let youtubeSubscriptions = URL(string: "https://m.youtube.com/feed/subscriptions")!
    /// Instagram's home feed limited to people you follow, newest first.
    static let instagramFollowing = URL(string: "https://www.instagram.com/?variant=following")!
    /// Search for people (the Search tab's page); profiles and their Follow button open from it.
    static let instagramSearch = URL(string: "https://www.instagram.com/explore/search/")!

    static func reelURL(_ id: String) -> URL {
        URL(string: "https://www.instagram.com/reel/\(id)/")!
    }

    static func shortURL(_ id: String) -> URL {
        URL(string: "https://m.youtube.com/shorts/\(id)")!
    }

    /// Where a site's tab starts, and where its blocked pages go: its first
    /// page that is switched on.
    static func start(for site: SiteID, features: Features = .strict) -> URL {
        features.pages(for: site)[0].start
    }

    // MARK: - Entry point

    static func decide(
        _ url: URL,
        in tab: SiteID,
        context: RouteContext = RouteContext(),
        policy: RoutePolicy = RoutePolicy()
    ) -> RouteDecision {
        guard let scheme = url.scheme?.lowercased() else { return .allow }

        if scheme != "http" && scheme != "https" {
            switch scheme {
            case "about", "blob":
                return .allow
            case "mailto", "tel", "sms":
                return .openExternal(url)
            default:
                // data:/javascript: pages, app schemes (instagram://, youtube://)
                // and anything else: never load or hand off.
                return .block
            }
        }

        guard let host = url.host?.lowercased() else { return .allow }

        if let target = unwrapRedirect(url) {
            return crossing(to: target, from: tab, policy)
        }

        let owner = Self.site(forHost: host)
        if owner != tab {
            // Sign-in pages on another host stay in this tab.
            if isAuthHost(url, for: tab) || isAuthPage(url, for: tab) { return .allow }
            guard let owner, policy.features.isEnabled(owner) else { return .openExternal(url) }
            return .switchTab(owner, url)
        }

        switch tab {
        case .instagram: return instagram(url, context, policy)
        case .youtube: return youtube(url, context, policy)
        default: return generic(url, in: tab, context, policy)
        }
    }

    // MARK: - Sites decided by their table

    /// Share-link hosts: one path segment that would otherwise look like a profile name.
    static let shortLinkHosts: Set<String> = ["vm.tiktok.com", "vt.tiktok.com", "pin.it", "fb.watch", "fb.me"]

    /// The switch a URL belongs to on a table-driven site, if any.
    static func feature(for url: URL, in spec: SiteSpec) -> String? {
        let host = url.host?.lowercased() ?? ""
        // A short link someone sent you is a shared video or pin, not a profile: it always opens.
        if shortLinkHosts.contains(host) { return nil }
        let seg = segments(url)
        for route in spec.routes {
            if let only = route.host, host != only, !host.hasSuffix("." + only) { continue }
            if route.paths.contains(where: { matches($0, seg, reserved: spec.reserved) }) {
                return route.feature
            }
        }
        return nil
    }

    /// One route pattern against a path. See `SiteRoute` for the pattern rules.
    static func matches(_ pattern: String, _ seg: [String], reserved: Set<String> = []) -> Bool {
        if pattern == "/**" { return true }
        var text = pattern
        let exact = text.hasSuffix("$")
        if exact { text.removeLast() }
        let parts = text.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        if parts.isEmpty { return seg.isEmpty }
        guard seg.count >= parts.count, !exact || seg.count == parts.count else { return false }
        for (i, part) in parts.enumerated() {
            let s = seg[i].lowercased()
            if part == "*" { continue }
            if part == ":user" {
                if reserved.contains(s) { return false }
                continue
            }
            if part != s { return false }
        }
        return true
    }

    static func generic(_ url: URL, in site: SiteID, _ ctx: RouteContext, _ policy: RoutePolicy) -> RouteDecision {
        let spec = site.spec
        guard let blocked = feature(for: url, in: spec), !policy.features.isOn(blocked, site) else {
            return .allow
        }
        // Blocked: go to the site's first page that is on. If that page is
        // behind the same switch (it should never be), use the account page.
        var target = start(for: site, features: policy.features)
        if feature(for: target, in: spec) == blocked { target = spec.accountURL }
        return same(target, url) ? .allow : .redirect(target)
    }

    /// Same page, ignoring a trailing slash and the query.
    private static func same(_ a: URL, _ b: URL) -> Bool {
        a.host?.lowercased() == b.host?.lowercased() && segments(a) == segments(b)
    }

    // MARK: - Hosts

    static func site(forHost host: String) -> SiteID? {
        SiteID.allCases.first { $0.spec.owns(host: host) }
    }

    /// A sign-in page on another host that this site needs inside its own
    /// tab (exact hosts from the site's table, some limited to a few paths).
    static func isAuthHost(_ url: URL, for tab: SiteID) -> Bool {
        guard let host = url.host?.lowercased(), let paths = tab.spec.auth[host] else { return false }
        if paths.isEmpty { return true }
        var path = url.path.lowercased()
        // Facebook's sign-in dialog carries an API version first: /v19.0/dialog/oauth.
        if let first = segments(url).first?.lowercased(), first.hasPrefix("v"), first.dropFirst().first?.isNumber == true,
           first.dropFirst().allSatisfy({ $0.isNumber || $0 == "." }) {
            path = String(path.dropFirst(first.count + 1))
        }
        return paths.contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    /// Google sign-in sometimes passes through www.google.com. Only its login
    /// paths load, and only in a tab that signs in with Google; search and
    /// everything else go to Safari.
    static let googleLoginPaths = ["/accounts", "/signin", "/sorry", "/recaptcha", "/gsi"]

    static func isAuthPage(_ url: URL, for tab: SiteID) -> Bool {
        guard tab.spec.auth["accounts.google.com"] != nil, url.host?.lowercased() == "www.google.com" else { return false }
        let path = url.path.lowercased()
        return googleLoginPaths.contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    /// Login pages that the Connect buttons open.
    static func loginURL(for site: SiteID) -> URL {
        site.spec.loginURL
    }

    /// Link-wrapping redirectors: returns the real destination.
    static func unwrapRedirect(_ url: URL) -> URL? {
        guard let host = url.host?.lowercased() else { return nil }
        let path = url.path

        if host == "l.instagram.com" {
            return queryURL(url, "u")
        }
        // "Open in app" links: keep them on the website.
        if host == "applink.instagram.com" {
            let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath ?? ""
            return URL(string: "https://www.instagram.com" + (path.isEmpty ? "/" : path))
        }
        if site(forHost: host) == .youtube, path == "/redirect" {
            return queryURL(url, "q")
        }
        if (host == "www.google.com" || host == "google.com"), path == "/url" {
            return queryURL(url, "q") ?? queryURL(url, "url")
        }
        // Outbound-link wrappers on the newer sites.
        if host == "out.reddit.com" {
            return queryURL(url, "url")
        }
        if (host == "l.facebook.com" || host == "lm.facebook.com"), path == "/l.php" {
            return queryURL(url, "u")
        }
        if site(forHost: host) == .linkedin, path == "/redir/redirect" || path == "/safety/go" {
            return queryURL(url, "url")
        }
        return nil
    }

    private static func crossing(to target: URL, from tab: SiteID, _ policy: RoutePolicy) -> RouteDecision {
        guard let host = target.host?.lowercased(), let site = site(forHost: host) else {
            return .openExternal(target)
        }
        if site == tab { return .redirect(target) }
        return policy.features.isEnabled(site) ? .switchTab(site, target) : .openExternal(target)
    }

    // MARK: - Instagram

    /// First path segments that are not usernames.
    static let instagramReserved: Set<String> = [
        "direct", "accounts", "p", "reel", "reels", "tv", "stories", "explore",
        "about", "legal", "challenge", "emails", "web", "api", "oauth", "privacy",
        "session", "your_activity", "notifications", "settings", "account_center", "ar",
        "create",
    ]

    static func instagram(_ url: URL, _ ctx: RouteContext, _ policy: RoutePolicy = RoutePolicy()) -> RouteDecision {
        let f = policy.features
        let seg = segments(url)
        guard let first = seg.first?.lowercased() else {
            // Home. With the feed (or following-only Reels) on, only the
            // Following view, never the recommended one.
            // (Following-only Reels collects its list from that feed; Reels = All doesn't need it.)
            guard f.igFeed || f.igReels == .following else { return .redirect(instagramInbox) }
            return queryValue(url, "variant") == "following" ? .allow : .redirect(instagramFollowing)
        }

        switch first {
        case "explore":
            // Search for people is its own switch. The explore grid is another.
            if seg.count >= 2, seg[1].lowercased() == "search" {
                return f.igSearch ? .allow : .redirect(instagramInbox)
            }
            return f.igExplore ? .allow : .redirect(instagramInbox)

        case "reels":
            // `/reels/` is the endless feed. `/reels/<id>/` is one reel.
            // `/reels/audio/<id>/` lists reels for a sound.
            guard seg.count >= 2, seg[1].lowercased() != "audio" else {
                switch f.igReels {
                case .all: return .allow
                case .following: return .redirect(instagramFollowing)
                case .off: return .redirect(instagramInbox)
                }
            }
            return reel(id: seg[1], ctx, policy)

        case "reel", "tv":
            guard seg.count >= 2 else { return .redirect(instagramInbox) }
            return reel(id: seg[1], ctx, policy)

        case "stories":
            guard f.igStories else { return .redirect(instagramInbox) }
            return stories(seg, ctx)

        case "create":
            return f.igPosting ? .allow : .redirect(instagramInbox)

        case "p":
            // A post's own comments page: /p/<id>/comments/
            if seg.count >= 3, seg[2].lowercased() == "comments", !f.igComments {
                return .redirect(URL(string: "https://www.instagram.com/p/\(seg[1])/")!)
            }
            return .allow

        case "accounts":
            if seg.count >= 2, seg[1].lowercased() == "activity" {
                return f.igNotifications ? .allow : .redirect(instagramInbox)
            }
            return .allow

        case "notifications":
            // The heart icon's page on newer mobile web.
            return f.igNotifications ? .allow : .redirect(instagramInbox)

        default:
            guard !instagramReserved.contains(first) else { return .allow }
            guard seg.count >= 2 else {
                // A profile page. Your own always opens.
                if let me = policy.me, me.lowercased() == first { return .allow }
                return f.igProfiles ? .allow : .redirect(instagramInbox)
            }
            let second = seg[1].lowercased()
            // Newer username-prefixed links: /<user>/reel/<id>/
            if (second == "reel" || second == "reels"), seg.count >= 3 {
                return reel(id: seg[2], ctx, policy)
            }
            // A profile's Reels tab: back to the profile grid unless Reels are on.
            if second == "reels" {
                return f.igReels == .off ? .redirect(URL(string: "https://www.instagram.com/\(seg[0])/")!) : .allow
            }
            if second == "saved" {
                return f.igSaved ? .allow : .redirect(instagramInbox)
            }
            return .allow
        }
    }

    /// One reel, by the Reels switch.
    private static func reel(id: String, _ ctx: RouteContext, _ policy: RoutePolicy) -> RouteDecision {
        switch policy.features.igReels {
        case .off:
            return singleReel(id: id, ctx)
        case .all:
            return .allow
        case .following:
            if policy.clips.contains(id) || ctx.fromSharedLink { return .allow }
            guard let prev = ctx.previous, let host = prev.host, site(forHost: host) == .instagram else {
                return .allow  // opened from outside the tab
            }
            let p = segments(prev)
            if p.first?.lowercased() == "direct" { return .allow }
            if let prevReel = reelID(p) {
                if prevReel == id { return .allow }
                // A swipe: on to the next reel from someone you follow, or stay on the last one.
                if let next = policy.clips.next(after: prevReel) { return .redirect(reelURL(next)) }
                return .redirect(prev)
            }
            // Someone you don't follow: stay where you were.
            return .redirect(prev)
        }
    }

    /// The reel id in an Instagram path, if it is a reel page.
    static func reelID(_ seg: [String]) -> String? {
        guard let first = seg.first?.lowercased() else { return nil }
        if ["reel", "reels", "tv"].contains(first) {
            return seg.count >= 2 && seg[1].lowercased() != "audio" ? seg[1] : nil
        }
        if !instagramReserved.contains(first), seg.count >= 3,
           ["reel", "reels"].contains(seg[1].lowercased()) {
            return seg[2]
        }
        return nil
    }

    private static func singleReel(id: String, _ ctx: RouteContext) -> RouteDecision {
        if ctx.fromSharedLink { return .allow }
        guard let prev = ctx.previous, let host = prev.host, site(forHost: host) == .instagram else {
            return .allow  // opened from outside the tab
        }
        let p = segments(prev)
        if p.first?.lowercased() == "direct" { return .allow }
        if let prevReel = reelID(p) {
            // Same reel (query or replaceState change) is fine. A new one is a swipe.
            return prevReel == id ? .allow : .redirect(instagramInbox)
        }
        // Opened from a profile grid or anywhere else: stay where you were.
        return .redirect(prev)
    }

    private static func stories(_ seg: [String], _ ctx: RouteContext) -> RouteDecision {
        guard seg.count >= 2 else { return .redirect(instagramInbox) }
        let owner = seg[1].lowercased()
        if ctx.fromSharedLink { return .allow }
        guard let prev = ctx.previous, let host = prev.host, site(forHost: host) == .instagram else {
            return .allow
        }
        let p = segments(prev).map { $0.lowercased() }
        // The story tray on the Following feed (home).
        guard let pFirst = p.first else { return .allow }
        if pFirst == "direct" { return .allow }
        // Highlights: open from a profile (or anywhere off a story), and move
        // within the same highlight. Never from someone's story into one.
        if owner == "highlights" {
            if pFirst == "stories" {
                return p.count >= 3 && p[1] == "highlights" && seg.count >= 3 && p[2] == seg[2].lowercased()
                    ? .allow : .redirect(instagramInbox)
            }
            return .allow
        }
        // Story ring on that person's profile.
        if pFirst == owner { return .allow }
        // Moving through one person's stories is fine. Auto-advancing to someone else is not.
        if pFirst == "stories", p.count >= 2, p[1] == owner { return .allow }
        return .redirect(instagramInbox)
    }

    // MARK: - YouTube

    /// `/feed/<name>` pages that are recommendation feeds.
    static let youtubeBlockedFeeds: Set<String> = [
        "", "explore", "trending", "what_to_watch", "storefront", "news_destination", "gaming",
    ]

    /// `/feed/<name>` pages that are your own library.
    static let youtubeLibraryFeeds: Set<String> = ["library", "history", "playlists", "you"]

    static func youtube(_ url: URL, _ ctx: RouteContext, _ policy: RoutePolicy = RoutePolicy()) -> RouteDecision {
        let f = policy.features
        let host = url.host?.lowercased() ?? ""
        let seg = segments(url)

        if host == "youtu.be" {
            guard let id = seg.first else { return .redirect(youtubeSubscriptions) }
            return .redirect(watchURL(id, time: queryValue(url, "t")))
        }

        guard let first = seg.first?.lowercased() else {
            return f.ytHome ? .allow : .redirect(youtubeSubscriptions)  // home
        }

        switch first {
        case "shorts":
            guard seg.count >= 2 else {
                return f.ytShorts == .all ? .allow : .redirect(youtubeSubscriptions)
            }
            return short(id: seg[1], ctx, policy)

        case "feed":
            let name = seg.count >= 2 ? seg[1].lowercased() : ""
            if youtubeBlockedFeeds.contains(name) { return f.ytHome ? .allow : .redirect(youtubeSubscriptions) }
            if youtubeLibraryFeeds.contains(name) { return f.ytLibrary ? .allow : .redirect(youtubeSubscriptions) }
            return .allow

        case "gaming", "explore", "trending", "hashtag":
            return f.ytHome ? .allow : .redirect(youtubeSubscriptions)

        case "results":
            return f.ytSearch ? .allow : .redirect(youtubeSubscriptions)

        default:
            // Channel Shorts tab: /@name/shorts, /channel/<id>/shorts, /c/<name>/shorts
            if seg.count >= 2, seg.last?.lowercased() == "shorts", f.ytShorts == .off {
                let kept = seg.dropLast().joined(separator: "/")
                return .redirect(URL(string: "https://m.youtube.com/\(kept)")!)
            }
            return .allow
        }
    }

    /// One Short, by the Shorts switch.
    private static func short(id: String, _ ctx: RouteContext, _ policy: RoutePolicy) -> RouteDecision {
        switch policy.features.ytShorts {
        case .off:
            // A short someone sent you plays once, as a normal video (no swipe feed).
            if ctx.fromSharedLink || !cameFromYouTube(ctx) {
                return .redirect(watchURL(id, time: nil))
            }
            return .redirect(youtubeSubscriptions)
        case .all:
            return .allow
        case .following:
            if policy.clips.contains(id) { return .allow }
            guard !ctx.fromSharedLink, cameFromYouTube(ctx), let prev = ctx.previous else {
                return .redirect(watchURL(id, time: nil))
            }
            let p = segments(prev)
            if p.first?.lowercased() == "shorts", p.count >= 2 {
                if p[1] == id { return .allow }
                // A swipe: on to the next Short from a channel you subscribe to, or stay on the last one.
                if let next = policy.clips.next(after: p[1]) { return .redirect(shortURL(next)) }
                return .redirect(prev)
            }
            // A channel you don't subscribe to: stay where you were.
            return .redirect(prev)
        }
    }

    /// The clip id in a URL (a Reel or a Short), if it is one.
    static func clipID(_ url: URL) -> String? {
        guard let host = url.host, let site = site(forHost: host) else { return nil }
        let seg = segments(url)
        switch site {
        case .instagram:
            return reelID(seg)
        case .youtube:
            guard seg.first?.lowercased() == "shorts", seg.count >= 2 else { return nil }
            return seg[1]
        default:
            return nil
        }
    }

    private static func cameFromYouTube(_ ctx: RouteContext) -> Bool {
        guard let host = ctx.previous?.host else { return false }
        return site(forHost: host) == .youtube
    }

    static func watchURL(_ id: String, time: String?) -> URL {
        var c = URLComponents(string: "https://m.youtube.com/watch")!
        var items = [URLQueryItem(name: "v", value: id)]
        if let time, !time.isEmpty { items.append(URLQueryItem(name: "t", value: time)) }
        c.queryItems = items
        return c.url!
    }

    // MARK: - Helpers

    static func segments(_ url: URL) -> [String] {
        url.path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
    }

    static func queryValue(_ url: URL, _ name: String) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == name })?.value
    }

    private static func queryURL(_ url: URL, _ name: String) -> URL? {
        guard let value = queryValue(url, name), let target = URL(string: value),
              let scheme = target.scheme?.lowercased(), scheme == "http" || scheme == "https"
        else { return nil }
        return target
    }
}
