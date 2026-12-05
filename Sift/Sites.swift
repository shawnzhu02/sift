import Foundation

/// Every app Sift can show. Each is one tab in the bottom bar, with its own
/// switches in Settings. Instagram and YouTube are on from the start; the
/// rest are turned on in Settings > Apps.
enum SiteID: String, CaseIterable, Identifiable, Codable {
    case instagram
    case youtube
    case reddit
    case linkedin
    case x
    case facebook
    case tiktok
    case threads
    case snapchat
    case pinterest
    case twitch

    var id: String { rawValue }

    var spec: SiteSpec { SiteSpec.all[self]! }
}

/// One switch in a site's section of Settings.
struct SiteFeature: Equatable {
    /// Short id. The page gets `no-<id>` on `<html data-sift>` while it is off.
    let id: String
    let title: String
    let symbol: String
    let detail: String
    /// The strict default.
    let on: Bool

    init(_ id: String, _ title: String, _ symbol: String, _ detail: String, on: Bool = false) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.detail = detail
        self.on = on
    }
}

/// One page inside a site's tab (the strip above the web page picks between them).
struct SitePage: Equatable, Identifiable {
    let id: String
    let title: String
    let url: String
    /// The switch that must be on for this page to exist. nil = always there.
    let needs: String?

    init(_ id: String, _ title: String, _ url: String, needs: String? = nil) {
        self.id = id
        self.title = title
        self.url = url
        self.needs = needs
    }

    var start: URL { URL(string: url)! }
}

/// URLs that belong to one switch. While the switch is off they go to the
/// site's first page instead.
///
/// A pattern is a path, matched segment by segment from the start:
/// - `/explore` matches `/explore` and everything under it
/// - `/` matches only the site's root
/// - `/**` matches every path (for a route tied to one host)
/// - `*` matches any one segment
/// - `:user` matches a first segment that is not one of the site's own words
///   (`reserved`), which is how most sites spell a profile
/// - a trailing `$` means nothing may follow (`/:user$` is a profile but not
///   one of its posts)
struct SiteRoute: Equatable {
    let feature: String
    let paths: [String]
    /// Only URLs on this host (or its subdomains). nil = any of the site's hosts.
    let host: String?

    init(_ feature: String, _ paths: [String], host: String? = nil) {
        self.feature = feature
        self.paths = paths
        self.host = host
    }
}

/// Everything Sift knows about one site. Adding a site is an entry here, a
/// case in `SiteID`, `<id>.css` and `<id>.js` in Resources, and their names in
/// `FilterUpdates.fileNames`.
struct SiteSpec {
    let id: SiteID
    let name: String
    /// SF Symbol for the tab and the badge, used only if the logo image is missing.
    let symbol: String
    /// Badge colors (0xRRGGBB): one for a flat badge, more for a gradient.
    let colors: [UInt32]
    /// New and less tested: off until turned on, and marked Beta in Settings.
    let beta: Bool
    /// The site's hosts: each one and its subdomains.
    let hosts: [String]
    /// Other hosts its sign-in passes through, with the paths allowed there
    /// (empty = any path). They load inside this site's tab.
    let auth: [String: [String]]
    let login: String
    /// Where the "signed in" cookie lives, and its names. `cookieValue`, when
    /// set, is what the cookie must hold (some sites keep it when signed out).
    let cookieDomains: [String]
    let cookies: Set<String>
    let cookieValue: String?
    /// The account or settings page: the Settings shortcut, and the page shown
    /// when every one of the site's pages is switched off.
    let account: String
    let pages: [SitePage]
    let features: [SiteFeature]
    /// Checked in order; the first route that matches decides.
    let routes: [SiteRoute]
    /// First path segments that are the site's own pages, not usernames.
    let reserved: Set<String>
    /// The site only works with a desktop browser (it shows "get the app" to phones).
    let desktop: Bool
    /// One line under the site's section in Settings.
    let note: String

    /// Sign-in with Google or Apple, which most sites offer.
    static let sso: [String: [String]] = [
        "accounts.google.com": [],
        // A fresh Google sign-in hops through here to set YouTube's cookie.
        "accounts.youtube.com": ["/accounts"],
        "appleid.apple.com": [],
    ]

    /// "Log in with Facebook" from Instagram: only Facebook's sign-in pages stay in the tab.
    /// The rest of Facebook is the Facebook app's (or Safari's), with its own filters.
    static let facebookLogin = ["/login", "/login.php", "/dialog", "/checkpoint", "/two_step_verification",
                                "/two_factor", "/recover", "/privacy/consent", "/oidc", "/cookie/consent"]

    /// The switch every site has: its own menu bar, which Sift's tabs replace.
    static let nav = SiteFeature(
        "nav", "Its own menu bar", "menubar.dock.rectangle",
        "The site's own bar of buttons. Off, Sift's tabs and pages stand in for it.")

    func feature(_ id: String) -> SiteFeature? {
        id == Self.nav.id ? Self.nav : features.first { $0.id == id }
    }

    /// The site's logo in the asset catalog (a template image, tinted where shown).
    var logo: String { "logo-\(id.rawValue)" }

    var accountURL: URL { URL(string: account)! }
    var loginURL: URL { URL(string: login)! }

    func owns(host: String) -> Bool {
        let h = host.lowercased()
        return hosts.contains { h == $0 || h.hasSuffix("." + $0) }
    }

    // MARK: - The table

    static let all: [SiteID: SiteSpec] = {
        var table: [SiteID: SiteSpec] = [:]
        for spec in [instagram, youtube, reddit, linkedin, x, facebook, tiktok, threads, snapchat, pinterest, twitch] {
            table[spec.id] = spec
        }
        return table
    }()

    // Instagram and YouTube have their own routers (Router.instagram, Router.youtube)
    // and typed switches (Features.ig*, Features.yt*), so they list no features
    // or routes here. Their pages' `needs` are answered by `Features.isOn`.

    static let instagram = SiteSpec(
        id: .instagram, name: "Instagram", symbol: "camera.fill",
        colors: [0x833AB4, 0xE1306C, 0xF77737], beta: false,
        hosts: ["instagram.com", "instagr.am"],
        auth: ["www.facebook.com": SiteSpec.facebookLogin, "m.facebook.com": SiteSpec.facebookLogin,
               "auth.meta.com": [], "accountscenter.meta.com": []],
        login: "https://www.instagram.com/accounts/login/?next=%2Fdirect%2Finbox%2F",
        cookieDomains: ["instagram.com"], cookies: ["sessionid"], cookieValue: nil,
        account: "https://www.instagram.com/accounts/edit/",
        pages: [
            SitePage("messages", "Messages", "https://www.instagram.com/direct/inbox/"),
            SitePage("feed", "Feed", "https://www.instagram.com/?variant=following", needs: "feed"),
            SitePage("search", "Search", "https://www.instagram.com/explore/search/", needs: "search"),
            SitePage("reels", "Reels", "https://www.instagram.com/reels/", needs: "reels"),
            SitePage("explore", "Explore", "https://www.instagram.com/explore/", needs: "explore"),
            SitePage("notifications", "Activity", "https://www.instagram.com/notifications/", needs: "notifications"),
            // Your own profile. It starts on the account page until Sift has
            // learned your username (see InstagramMe), then on your profile.
            SitePage("profile", "Profile", "https://www.instagram.com/accounts/edit/"),
        ],
        features: [], routes: [], reserved: [], desktop: false,
        note: "Your DMs are always on.")

    static let youtube = SiteSpec(
        id: .youtube, name: "YouTube", symbol: "play.rectangle.fill",
        colors: [0xFF0000], beta: false,
        hosts: ["youtube.com", "youtu.be"],
        auth: ["accounts.google.com": [], "consent.google.com": [], "myaccount.google.com": [], "gds.google.com": []],
        login: "https://accounts.google.com/ServiceLogin?service=youtube&passive=true&continue=https%3A%2F%2Fwww.youtube.com%2Fsignin%3Faction_handle_signin%3Dtrue%26app%3Dm%26next%3D%252Ffeed%252Fsubscriptions",
        cookieDomains: ["youtube.com"], cookies: ["LOGIN_INFO", "SID", "__Secure-3PSID"], cookieValue: nil,
        account: "https://myaccount.google.com/",
        pages: [
            SitePage("subscriptions", "Subscriptions", "https://m.youtube.com/feed/subscriptions"),
            SitePage("shorts", "Shorts", "https://m.youtube.com/shorts", needs: "shorts"),
            SitePage("home", "Home", "https://m.youtube.com/", needs: "home"),
            SitePage("library", "Library", "https://m.youtube.com/feed/library", needs: "library"),
        ],
        features: [], routes: [], reserved: [], desktop: false,
        note: "Your Subscriptions are always on.")

    static let reddit = SiteSpec(
        id: .reddit, name: "Reddit", symbol: "bubble.left.and.text.bubble.right.fill",
        colors: [0xFF4500], beta: true,
        hosts: ["reddit.com", "redd.it"],
        auth: sso,
        login: "https://www.reddit.com/login/",
        cookieDomains: ["reddit.com"], cookies: ["reddit_session"], cookieValue: nil,
        account: "https://www.reddit.com/settings/",
        pages: [
            SitePage("home", "Home", "https://www.reddit.com/", needs: "home"),
            SitePage("search", "Search", "https://www.reddit.com/search/", needs: "search"),
            SitePage("chat", "Chat", "https://chat.reddit.com/", needs: "chat"),
            SitePage("inbox", "Inbox", "https://www.reddit.com/notifications", needs: "notifications"),
        ],
        features: [
            SiteFeature("home", "Home feed", "house", "Posts from the communities you joined."),
            SiteFeature("popular", "Popular and All", "flame", "Reddit's site-wide feeds."),
            SiteFeature("communities", "Communities", "person.3", "Open a community's page.", on: true),
            SiteFeature("comments", "Comments", "text.bubble", "Comments under a post.", on: true),
            SiteFeature("search", "Search", "magnifyingglass", "Search posts and communities.", on: true),
            SiteFeature("chat", "Chat", "bubble.left.and.bubble.right", "Reddit chat.", on: true),
            SiteFeature("notifications", "Inbox", "bell", "Replies, mentions and messages.", on: true),
            SiteFeature("profiles", "Profiles", "person.crop.circle", "Open people's profile pages.", on: true),
            SiteFeature("posting", "Posting", "plus.app", "Make posts."),
        ],
        routes: [
            SiteRoute("chat", ["/**"], host: "chat.reddit.com"),
            SiteRoute("posting", ["/submit", "/r/*/submit"]),
            SiteRoute("popular", ["/r/popular", "/r/all"]),
            SiteRoute("home", ["/", "/best", "/hot", "/new", "/top", "/rising"]),
            SiteRoute("communities", ["/r/*$", "/r/*/hot", "/r/*/new", "/r/*/top", "/r/*/rising", "/subreddits", "/communities"]),
            SiteRoute("search", ["/search"]),
            SiteRoute("notifications", ["/notifications", "/message"]),
            SiteRoute("profiles", ["/user", "/u"]),
        ],
        reserved: [], desktop: false,
        note: "A post someone sends you always opens. Promoted posts are always hidden.")

    static let linkedin = SiteSpec(
        id: .linkedin, name: "LinkedIn", symbol: "briefcase.fill",
        colors: [0x0A66C2], beta: true,
        hosts: ["linkedin.com"],
        auth: sso,
        login: "https://www.linkedin.com/login",
        cookieDomains: ["linkedin.com"], cookies: ["li_at"], cookieValue: nil,
        account: "https://www.linkedin.com/mypreferences/m/categories/account",
        pages: [
            SitePage("messages", "Messages", "https://www.linkedin.com/messaging/", needs: "messaging"),
            SitePage("feed", "Feed", "https://www.linkedin.com/feed/", needs: "feed"),
            SitePage("jobs", "Jobs", "https://www.linkedin.com/jobs/", needs: "jobs"),
            SitePage("network", "Network", "https://www.linkedin.com/mynetwork/", needs: "network"),
            SitePage("alerts", "Alerts", "https://www.linkedin.com/notifications/", needs: "notifications"),
        ],
        features: [
            SiteFeature("messaging", "Messaging", "bubble.left.and.bubble.right", "Your conversations.", on: true),
            SiteFeature("feed", "Feed", "square.grid.2x2", "The home feed."),
            SiteFeature("suggested", "Suggested and promoted", "sparkles", "Promoted posts, \"Suggested\" and \"People you may know\" blocks."),
            SiteFeature("jobs", "Jobs", "briefcase", "Job search and your applications.", on: true),
            SiteFeature("network", "My Network", "person.2", "Invitations and connections.", on: true),
            SiteFeature("notifications", "Notifications", "bell", "Your alerts.", on: true),
            SiteFeature("search", "Search", "magnifyingglass", "Search people, companies and posts.", on: true),
            SiteFeature("profiles", "Profiles", "person.crop.circle", "People, company and school pages.", on: true),
            SiteFeature("news", "News and games", "newspaper", "LinkedIn News, newsletters, games and video."),
        ],
        routes: [
            SiteRoute("feed", ["/", "/feed$", "/feed/following", "/feed/hashtag"]),
            SiteRoute("messaging", ["/messaging"]),
            SiteRoute("jobs", ["/jobs", "/my-items"]),
            SiteRoute("network", ["/mynetwork"]),
            SiteRoute("notifications", ["/notifications"]),
            SiteRoute("search", ["/search"]),
            SiteRoute("news", ["/news", "/games", "/video", "/newsletters", "/pulse", "/learning", "/today"]),
            SiteRoute("profiles", ["/in", "/company", "/school", "/showcase"]),
        ],
        reserved: [], desktop: false,
        note: "A post someone sends you always opens.")

    static let x = SiteSpec(
        id: .x, name: "X", symbol: "xmark",
        colors: [0x000000], beta: true,
        hosts: ["x.com", "twitter.com"],
        auth: sso,
        login: "https://x.com/i/flow/login",
        cookieDomains: ["x.com", "twitter.com"], cookies: ["auth_token"], cookieValue: nil,
        account: "https://x.com/settings",
        pages: [
            SitePage("home", "Home", "https://x.com/home", needs: "home"),
            SitePage("search", "Search", "https://x.com/search", needs: "search"),
            SitePage("messages", "Messages", "https://x.com/messages", needs: "messages"),
            SitePage("alerts", "Alerts", "https://x.com/notifications", needs: "notifications"),
            SitePage("explore", "Explore", "https://x.com/explore", needs: "explore"),
        ],
        features: [
            SiteFeature("home", "Home timeline", "house", "Posts from people you follow."),
            SiteFeature("foryou", "For you", "sparkles", "The recommended timeline. Off, Home stays on Following."),
            SiteFeature("explore", "Explore and trends", "number", "Trending topics and the Explore page."),
            SiteFeature("suggested", "Who to follow and ads", "person.badge.plus", "Follow suggestions and promoted posts."),
            SiteFeature("search", "Search", "magnifyingglass", "Search posts and people.", on: true),
            SiteFeature("messages", "Messages", "envelope", "Your direct messages.", on: true),
            SiteFeature("notifications", "Notifications", "bell", "Replies, likes and mentions.", on: true),
            SiteFeature("profiles", "Profiles", "person.crop.circle", "Open people's profile pages.", on: true),
            SiteFeature("posting", "Posting", "square.and.pencil", "Write posts and replies."),
            SiteFeature("communities", "Communities and Spaces", "person.3", "Communities, Spaces and lists."),
        ],
        routes: [
            SiteRoute("home", ["/", "/home"]),
            SiteRoute("explore", ["/explore", "/i/trends", "/i/topics"]),
            SiteRoute("search", ["/search"]),
            SiteRoute("messages", ["/messages", "/i/chat"]),
            SiteRoute("notifications", ["/notifications"]),
            SiteRoute("posting", ["/compose", "/intent/post", "/intent/tweet"]),
            SiteRoute("communities", ["/i/communities", "/communities", "/i/spaces", "/i/lists", "/:user/lists"]),
            SiteRoute("profiles", ["/:user$", "/:user/with_replies", "/:user/media", "/:user/likes", "/:user/followers", "/:user/following"]),
        ],
        reserved: ["home", "explore", "search", "messages", "notifications", "compose", "i", "settings", "intent",
                   "login", "logout", "signup", "account", "communities", "tos", "privacy", "share", "hashtag", "jobs"],
        desktop: false,
        note: "A post someone sends you always opens.")

    static let facebook = SiteSpec(
        id: .facebook, name: "Facebook", symbol: "person.2.fill",
        colors: [0x1877F2], beta: true,
        hosts: ["facebook.com", "messenger.com", "fb.com", "fb.watch", "fb.me"],
        auth: ["auth.meta.com": [], "accountscenter.meta.com": []],
        login: "https://m.facebook.com/login/",
        cookieDomains: ["facebook.com"], cookies: ["c_user"], cookieValue: nil,
        account: "https://m.facebook.com/settings/",
        pages: [
            SitePage("feed", "Feed", "https://m.facebook.com/", needs: "feed"),
            SitePage("messages", "Messages", "https://www.facebook.com/messages/", needs: "messages"),
            SitePage("groups", "Groups", "https://m.facebook.com/groups/feed/", needs: "groups"),
            SitePage("alerts", "Alerts", "https://m.facebook.com/notifications/", needs: "notifications"),
            SitePage("market", "Marketplace", "https://m.facebook.com/marketplace/", needs: "marketplace"),
        ],
        features: [
            SiteFeature("feed", "Feed", "square.grid.2x2", "The home feed."),
            SiteFeature("suggested", "Suggested and sponsored", "sparkles", "Sponsored posts, \"Suggested for you\" and \"People you may know\"."),
            SiteFeature("reels", "Reels", "play.square.stack", "Reels and the Reels shelf."),
            SiteFeature("stories", "Stories", "circle.dashed", "The stories row and story pages."),
            SiteFeature("watch", "Video", "play.tv", "The Video tab."),
            SiteFeature("marketplace", "Marketplace", "bag", "Buy and sell."),
            SiteFeature("groups", "Groups", "person.3", "Your groups.", on: true),
            SiteFeature("messages", "Messages", "bubble.left.and.bubble.right", "Messenger.", on: true),
            SiteFeature("notifications", "Notifications", "bell", "Your alerts.", on: true),
            SiteFeature("search", "Search", "magnifyingglass", "Search people, pages and groups.", on: true),
            SiteFeature("profiles", "Profiles", "person.crop.circle", "People's profiles and pages.", on: true),
        ],
        routes: [
            SiteRoute("messages", ["/**"], host: "messenger.com"),
            SiteRoute("feed", ["/", "/home.php"]),
            SiteRoute("reels", ["/reel", "/reels"]),
            SiteRoute("stories", ["/stories"]),
            SiteRoute("watch", ["/watch", "/video", "/videos", "/gaming"]),
            SiteRoute("marketplace", ["/marketplace"]),
            SiteRoute("groups", ["/groups"]),
            SiteRoute("messages", ["/messages"]),
            SiteRoute("notifications", ["/notifications"]),
            SiteRoute("search", ["/search"]),
            SiteRoute("profiles", ["/profile.php", "/people", "/:user$"]),
        ],
        reserved: ["home.php", "reel", "reels", "stories", "watch", "video", "videos", "gaming", "marketplace", "groups",
                   "messages", "notifications", "search", "profile.php", "people", "login", "login.php", "settings",
                   "privacy", "help", "policies", "checkpoint", "recover", "dialog", "share", "sharer", "story.php",
                   "photo.php", "photo", "permalink.php", "events", "friends", "bookmarks", "menu", "pages", "saved",
                   "l.php", "a", "ajax", "logout.php", "two_step_verification", "reg", "r.php", "hashtag"],
        desktop: false,
        note: "Facebook's phone website pushes its app; some parts may not open here.")

    static let tiktok = SiteSpec(
        id: .tiktok, name: "TikTok", symbol: "music.note",
        colors: [0x010101, 0xEE1D52], beta: true,
        hosts: ["tiktok.com"],
        auth: sso,
        login: "https://www.tiktok.com/login",
        cookieDomains: ["tiktok.com"], cookies: ["sessionid", "sid_tt"], cookieValue: nil,
        account: "https://www.tiktok.com/setting",
        pages: [
            SitePage("following", "Following", "https://www.tiktok.com/following", needs: "following"),
            SitePage("messages", "Messages", "https://www.tiktok.com/messages", needs: "messages"),
            SitePage("search", "Search", "https://www.tiktok.com/search", needs: "search"),
            SitePage("foryou", "For You", "https://www.tiktok.com/foryou", needs: "foryou"),
        ],
        features: [
            SiteFeature("following", "Following", "person.2", "Videos from people you follow."),
            SiteFeature("foryou", "For You", "sparkles", "The recommended feed."),
            SiteFeature("explore", "Explore", "safari", "Explore, hashtags and sounds."),
            SiteFeature("live", "Live", "dot.radiowaves.left.and.right", "Live streams."),
            SiteFeature("search", "Search", "magnifyingglass", "Search videos and people.", on: true),
            SiteFeature("messages", "Messages", "bubble.left.and.bubble.right", "Your direct messages.", on: true),
            SiteFeature("profiles", "Profiles", "person.crop.circle", "Open people's profile pages.", on: true),
            SiteFeature("comments", "Comments", "text.bubble", "Comments on a video.", on: true),
        ],
        routes: [
            SiteRoute("foryou", ["/", "/foryou", "/en"]),
            SiteRoute("following", ["/following", "/friends"]),
            SiteRoute("explore", ["/explore", "/discover", "/tag", "/music", "/channel", "/topics"]),
            SiteRoute("live", ["/live", "/:user/live"]),
            SiteRoute("search", ["/search"]),
            SiteRoute("messages", ["/messages"]),
            SiteRoute("profiles", ["/:user$"]),
        ],
        reserved: ["foryou", "following", "friends", "explore", "discover", "tag", "music", "channel", "topics", "live",
                   "search", "messages", "login", "signup", "setting", "settings", "legal", "about", "en", "t", "v",
                   "share", "embed", "upload", "coin", "inbox", "logout", "passport", "download"],
        desktop: false,
        note: "A video someone sends you always opens. TikTok's website pushes its app; some parts may not open here.")

    static let threads = SiteSpec(
        id: .threads, name: "Threads", symbol: "at",
        colors: [0x101010], beta: true,
        hosts: ["threads.com", "threads.net"],
        // Threads signs in with Instagram: only its sign-in pages load here.
        auth: ["www.instagram.com": ["/accounts", "/oauth", "/challenge", "/api", "/consent"],
               "auth.meta.com": [], "accountscenter.meta.com": []],
        login: "https://www.threads.com/login",
        cookieDomains: ["threads.com", "threads.net"], cookies: ["sessionid"], cookieValue: nil,
        account: "https://www.threads.com/settings",
        pages: [
            SitePage("following", "Following", "https://www.threads.com/following", needs: "following"),
            SitePage("search", "Search", "https://www.threads.com/search", needs: "search"),
            SitePage("activity", "Activity", "https://www.threads.com/activity", needs: "activity"),
            SitePage("foryou", "For you", "https://www.threads.com/", needs: "foryou"),
        ],
        features: [
            SiteFeature("following", "Following", "person.2", "Posts from people you follow."),
            SiteFeature("foryou", "For you", "sparkles", "The recommended feed."),
            SiteFeature("search", "Search", "magnifyingglass", "Search people and posts.", on: true),
            SiteFeature("activity", "Activity", "heart", "Replies, likes and follows.", on: true),
            SiteFeature("profiles", "Profiles", "person.crop.circle", "Open people's profile pages.", on: true),
            SiteFeature("posting", "Posting", "square.and.pencil", "Write posts and replies."),
        ],
        routes: [
            SiteRoute("foryou", ["/", "/for_you"]),
            SiteRoute("following", ["/following", "/liked", "/saved"]),
            SiteRoute("search", ["/search"]),
            SiteRoute("activity", ["/activity"]),
            SiteRoute("profiles", ["/:user$", "/:user/replies", "/:user/reposts", "/:user/media"]),
        ],
        reserved: ["for_you", "following", "liked", "saved", "search", "activity", "login", "settings", "legal",
                   "privacy", "about", "t", "intent", "accounts", "custom_feed", "insights"],
        desktop: false,
        note: "A post someone sends you always opens.")

    static let snapchat = SiteSpec(
        id: .snapchat, name: "Snapchat", symbol: "bolt.horizontal.circle.fill",
        colors: [0xF7D800], beta: true,
        hosts: ["snapchat.com"],
        auth: sso,
        login: "https://accounts.snapchat.com/accounts/v2/login",
        cookieDomains: ["snapchat.com"], cookies: ["sc-a-session", "__Host-sc-a-auth-session", "sc-a-nonce"], cookieValue: nil,
        account: "https://accounts.snapchat.com/accounts/welcome",
        pages: [
            SitePage("chat", "Chat", "https://www.snapchat.com/web/", needs: "chat"),
            SitePage("stories", "Stories", "https://www.snapchat.com/discover", needs: "stories"),
            SitePage("spotlight", "Spotlight", "https://www.snapchat.com/spotlight", needs: "spotlight"),
        ],
        features: [
            SiteFeature("chat", "Chat", "bubble.left.and.bubble.right", "Chats and snaps from friends.", on: true),
            SiteFeature("stories", "Stories", "circle.dashed", "Stories and Discover."),
            SiteFeature("spotlight", "Spotlight", "play.square.stack", "The short-video feed."),
        ],
        routes: [
            SiteRoute("spotlight", ["/spotlight", "/t", "/lens"]),
            SiteRoute("stories", ["/discover", "/stories", "/p", "/add"]),
            SiteRoute("chat", ["/web"]),
        ],
        reserved: [], desktop: true,
        note: "Snapchat's website is made for computers, so the page is small on a phone.")

    static let pinterest = SiteSpec(
        id: .pinterest, name: "Pinterest", symbol: "pin.fill",
        colors: [0xE60023], beta: true,
        hosts: ["pinterest.com", "pin.it"],
        auth: sso,
        login: "https://www.pinterest.com/login/",
        cookieDomains: ["pinterest.com"], cookies: ["_auth"], cookieValue: "1",
        account: "https://www.pinterest.com/settings/",
        pages: [
            SitePage("home", "Home", "https://www.pinterest.com/", needs: "home"),
            SitePage("search", "Search", "https://www.pinterest.com/search/", needs: "search"),
            SitePage("alerts", "Updates", "https://www.pinterest.com/notifications/", needs: "notifications"),
            SitePage("explore", "Explore", "https://www.pinterest.com/ideas/", needs: "explore"),
        ],
        features: [
            SiteFeature("home", "Home feed", "house", "Pins picked for you."),
            SiteFeature("explore", "Explore", "safari", "Trending ideas and today's picks."),
            SiteFeature("related", "More like this", "square.stack.3d.up", "Related pins under a pin."),
            SiteFeature("shopping", "Shopping", "bag", "Shop pages and product pins."),
            SiteFeature("search", "Search", "magnifyingglass", "Search pins.", on: true),
            SiteFeature("notifications", "Updates and messages", "bell", "Your updates and inbox.", on: true),
            SiteFeature("profiles", "Profiles and boards", "person.crop.circle", "Your boards and other people's.", on: true),
        ],
        routes: [
            SiteRoute("home", ["/", "/homefeed"]),
            SiteRoute("explore", ["/ideas", "/today", "/explore", "/videos", "/watch"]),
            SiteRoute("shopping", ["/shopping", "/shop"]),
            SiteRoute("search", ["/search"]),
            SiteRoute("notifications", ["/notifications", "/messages", "/inbox"]),
            SiteRoute("profiles", ["/:user$", "/:user/*$"]),
        ],
        reserved: ["homefeed", "ideas", "today", "explore", "videos", "watch", "shopping", "shop", "search",
                   "notifications", "messages", "inbox", "pin", "login", "settings", "business", "about", "_",
                   "resource", "oauth", "password", "signup", "logout", "offsite", "_auth"],
        desktop: false,
        note: "A pin someone sends you always opens.")

    static let twitch = SiteSpec(
        id: .twitch, name: "Twitch", symbol: "gamecontroller.fill",
        colors: [0x9146FF], beta: true,
        hosts: ["twitch.tv"],
        auth: sso,
        login: "https://www.twitch.tv/login",
        cookieDomains: ["twitch.tv"], cookies: ["auth-token"], cookieValue: nil,
        account: "https://m.twitch.tv/settings",
        pages: [
            SitePage("following", "Following", "https://m.twitch.tv/directory/following", needs: "following"),
            SitePage("search", "Search", "https://m.twitch.tv/search", needs: "search"),
            SitePage("browse", "Browse", "https://m.twitch.tv/directory", needs: "browse"),
            SitePage("home", "Home", "https://m.twitch.tv/", needs: "home"),
        ],
        features: [
            SiteFeature("following", "Following", "heart", "Channels you follow that are live.", on: true),
            SiteFeature("home", "Home", "house", "Recommended streams."),
            SiteFeature("browse", "Browse", "square.grid.2x2", "Categories and every live channel."),
            SiteFeature("clips", "Clips", "scissors", "Clips and a channel's Clips tab."),
            SiteFeature("chat", "Chat", "text.bubble", "The chat next to a stream.", on: true),
            SiteFeature("search", "Search", "magnifyingglass", "Search channels and games.", on: true),
            SiteFeature("channels", "Channels", "person.crop.circle", "Open a channel and watch it.", on: true),
        ],
        routes: [
            SiteRoute("clips", ["/**"], host: "clips.twitch.tv"),
            SiteRoute("following", ["/directory/following"]),
            SiteRoute("browse", ["/directory"]),
            SiteRoute("home", ["/"]),
            SiteRoute("search", ["/search"]),
            SiteRoute("clips", ["/:user/clips", "/:user/clip", "/clip"]),
            SiteRoute("channels", ["/:user$", "/:user/videos", "/:user/about", "/:user/schedule", "/videos"]),
        ],
        reserved: ["directory", "search", "login", "signup", "settings", "videos", "clip", "p", "subscriptions",
                   "wallet", "inventory", "drops", "turbo", "prime", "jobs", "store", "downloads", "friends",
                   "messages", "payments", "privacy", "legal", "user", "activate", "passport-callback"],
        desktop: false,
        note: "Ads inside a stream come from the stream itself and can't be hidden.")
}
