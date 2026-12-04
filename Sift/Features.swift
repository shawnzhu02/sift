import Foundation

/// How much of a site's short-video feed (Reels, Shorts) Sift lets through.
enum ClipMode: String, Codable, CaseIterable, Identifiable {
    /// Clips open only from a DM or a shared link, one at a time.
    case off
    /// Only clips from accounts you follow or subscribe to. Swiping moves
    /// through them and stops at the last one, never into recommendations.
    case following
    /// The site's whole feed, recommendations included.
    case all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "Off"
        case .following: return "Following"
        case .all: return "All"
        }
    }
}

/// Every switch in Settings. The defaults are Sift's strict setup: DMs and
/// Subscriptions, nothing that feeds you more.
struct Features: Codable, Equatable {
    // MARK: Instagram

    /// The home feed, as the Following view (newest posts from people you follow).
    var igFeed = false
    var igReels: ClipMode = .off
    /// Stories (still one person at a time; never auto-advancing to someone else).
    var igStories = true
    /// Profile pages.
    var igProfiles = true
    /// Making posts (Instagram's Create button and pages).
    var igPosting = false
    /// The Explore grid.
    var igExplore = false
    /// Search for people.
    var igSearch = true
    /// The activity / notifications page.
    var igNotifications = true
    /// With the feed on: it ends at posts you have already seen (or older than 3 days).
    var igFeedCaughtUp = true
    /// With the feed on: at most this many posts per visit. 0 = no limit.
    var igFeedMax = 30

    // MARK: YouTube

    var ytShorts: ClipMode = .off
    /// The recommended Home feed and trending pages.
    var ytHome = false
    var ytSearch = true
    var ytComments = true
    /// Related videos under a video, and the end screen.
    var ytUpNext = false
    /// Playing the next video on its own when one ends.
    var ytAutoplay = false
    /// Library, history and playlists.
    var ytLibrary = true

    // MARK: Switches added with the apps update (defaults = how Sift behaved before)

    /// "Suggested for you", "More posts from" and similar recommended blocks.
    var igSuggested = false
    /// Comments under a post.
    var igComments = true
    /// Your saved posts.
    var igSaved = true
    /// Instagram's own bottom bar.
    var igNav = false
    /// Captions on videos. Off, Sift keeps them switched off.
    var ytCaptions = false
    /// YouTube's own bottom bar.
    var ytNav = false

    // MARK: Apps

    /// Apps switched on or off by hand, by site id. A missing one takes the
    /// site's default: Instagram and YouTube on, the newer (beta) ones off.
    var apps: [String: Bool] = [:]
    /// The order of the app tabs, by site id. Sites not listed come after, in
    /// their built-in order.
    var order: [String] = []
    /// Switches of the table-driven sites, keyed "<site>.<feature>". A missing
    /// one takes the default from the site's table.
    var site: [String: Bool] = [:]

    static let strict = Features()

    /// True when every switch is at its strict default. Which apps are on,
    /// and their order, are not switches.
    var isStrict: Bool {
        var copy = self
        copy.apps = [:]
        copy.order = []
        return copy == Features()
    }

    /// The strict switches, keeping which apps are on and their order.
    var madeStrict: Features {
        var f = Features()
        f.apps = apps
        f.order = order
        return f
    }

    // MARK: Apps and their pages

    func isEnabled(_ site: SiteID) -> Bool {
        apps[site.rawValue] ?? !site.spec.beta
    }

    mutating func setEnabled(_ site: SiteID, _ on: Bool) {
        // Only differences from the default are stored.
        apps[site.rawValue] = on == !site.spec.beta ? nil : on
    }

    /// Every app, in the user's order.
    var orderedSites: [SiteID] {
        var seen = Set<SiteID>()
        var list: [SiteID] = []
        for site in order.compactMap(SiteID.init(rawValue:)) + SiteID.allCases where !seen.contains(site) {
            seen.insert(site)
            list.append(site)
        }
        return list
    }

    /// The apps that are on, in the user's order. One tab each.
    var enabledSites: [SiteID] {
        orderedSites.filter(isEnabled)
    }

    mutating func moveSites(from source: IndexSet, to destination: Int) {
        var list = orderedSites
        let moved = source.sorted().map { list[$0] }
        let before = source.filter { $0 < destination }.count
        for index in source.sorted(by: >) { list.remove(at: index) }
        list.insert(contentsOf: moved, at: destination - before)
        order = list == SiteID.allCases ? [] : list.map(\.rawValue)
    }

    /// Whether one switch is on, by the id used in the site tables
    /// (`SitePage.needs`, `SiteRoute.feature`).
    func isOn(_ feature: String, _ site: SiteID) -> Bool {
        switch site {
        case .instagram:
            switch feature {
            case "feed": return igFeed
            case "reels": return igReels != .off
            case "stories": return igStories
            case "profiles": return igProfiles
            case "posting": return igPosting
            case "explore": return igExplore
            case "search": return igSearch
            case "notifications": return igNotifications
            case "suggested": return igSuggested
            case "comments": return igComments
            case "saved": return igSaved
            case "nav": return igNav
            default: return true
            }
        case .youtube:
            switch feature {
            case "shorts": return ytShorts != .off
            case "home": return ytHome
            case "search": return ytSearch
            case "comments": return ytComments
            case "upnext": return ytUpNext
            case "autoplay": return ytAutoplay
            case "library": return ytLibrary
            case "captions": return ytCaptions
            case "nav": return ytNav
            default: return true
            }
        default:
            return self.site["\(site.rawValue).\(feature)"] ?? site.spec.feature(feature)?.on ?? true
        }
    }

    /// Sets a switch of a table-driven site.
    mutating func set(_ feature: String, _ site: SiteID, _ on: Bool) {
        let fallback = site.spec.feature(feature)?.on ?? true
        self.site["\(site.rawValue).\(feature)"] = on == fallback ? nil : on
    }

    /// The pages in a site's tab right now. Never empty: with every page
    /// switched off, the site's account page stands in.
    func pages(for site: SiteID) -> [SitePage] {
        let spec = site.spec
        let open = spec.pages.filter { page in page.needs.map { isOn($0, site) } ?? true }
        return open.isEmpty ? [SitePage("account", "Account", spec.account)] : open
    }

    /// Normal Instagram minus Reels and Explore: the Following feed (which
    /// ends), posting, stories, profiles, search and notifications.
    static var everythingButReels: Features {
        var f = Features()
        f.igFeed = true
        f.igPosting = true
        f.igReels = .off
        f.igExplore = false
        return f
    }

    /// Instagram's own switches, leaving YouTube's as they are.
    func applyingInstagram(from other: Features) -> Features {
        var f = self
        f.igFeed = other.igFeed
        f.igReels = other.igReels
        f.igStories = other.igStories
        f.igProfiles = other.igProfiles
        f.igPosting = other.igPosting
        f.igExplore = other.igExplore
        f.igSearch = other.igSearch
        f.igNotifications = other.igNotifications
        f.igFeedCaughtUp = other.igFeedCaughtUp
        f.igFeedMax = other.igFeedMax
        return f
    }

    init() {}

    /// Missing keys (from an older version) keep their defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Features()
        igFeed = try c.decodeIfPresent(Bool.self, forKey: .igFeed) ?? d.igFeed
        igReels = (try? c.decodeIfPresent(ClipMode.self, forKey: .igReels)) ?? d.igReels
        igStories = try c.decodeIfPresent(Bool.self, forKey: .igStories) ?? d.igStories
        igProfiles = try c.decodeIfPresent(Bool.self, forKey: .igProfiles) ?? d.igProfiles
        igPosting = try c.decodeIfPresent(Bool.self, forKey: .igPosting) ?? d.igPosting
        igExplore = try c.decodeIfPresent(Bool.self, forKey: .igExplore) ?? d.igExplore
        igSearch = try c.decodeIfPresent(Bool.self, forKey: .igSearch) ?? d.igSearch
        igNotifications = try c.decodeIfPresent(Bool.self, forKey: .igNotifications) ?? d.igNotifications
        igFeedCaughtUp = try c.decodeIfPresent(Bool.self, forKey: .igFeedCaughtUp) ?? d.igFeedCaughtUp
        igFeedMax = try c.decodeIfPresent(Int.self, forKey: .igFeedMax) ?? d.igFeedMax
        ytShorts = (try? c.decodeIfPresent(ClipMode.self, forKey: .ytShorts)) ?? d.ytShorts
        ytHome = try c.decodeIfPresent(Bool.self, forKey: .ytHome) ?? d.ytHome
        ytSearch = try c.decodeIfPresent(Bool.self, forKey: .ytSearch) ?? d.ytSearch
        ytComments = try c.decodeIfPresent(Bool.self, forKey: .ytComments) ?? d.ytComments
        ytUpNext = try c.decodeIfPresent(Bool.self, forKey: .ytUpNext) ?? d.ytUpNext
        ytAutoplay = try c.decodeIfPresent(Bool.self, forKey: .ytAutoplay) ?? d.ytAutoplay
        ytLibrary = try c.decodeIfPresent(Bool.self, forKey: .ytLibrary) ?? d.ytLibrary
        igSuggested = try c.decodeIfPresent(Bool.self, forKey: .igSuggested) ?? d.igSuggested
        igComments = try c.decodeIfPresent(Bool.self, forKey: .igComments) ?? d.igComments
        igSaved = try c.decodeIfPresent(Bool.self, forKey: .igSaved) ?? d.igSaved
        igNav = try c.decodeIfPresent(Bool.self, forKey: .igNav) ?? d.igNav
        ytCaptions = try c.decodeIfPresent(Bool.self, forKey: .ytCaptions) ?? d.ytCaptions
        ytNav = try c.decodeIfPresent(Bool.self, forKey: .ytNav) ?? d.ytNav
        apps = (try? c.decodeIfPresent([String: Bool].self, forKey: .apps)) ?? [:]
        order = (try? c.decodeIfPresent([String].self, forKey: .order)) ?? []
        site = (try? c.decodeIfPresent([String: Bool].self, forKey: .site)) ?? [:]
    }

    /// Only Instagram and YouTube have a following-only clip mode.
    func clips(_ site: SiteID) -> ClipMode {
        switch site {
        case .instagram: return igReels
        case .youtube: return ytShorts
        default: return .off
        }
    }

    /// Words for the page's `html[data-sift]` attribute. The CSS and the
    /// hider scripts key off these, so turning a switch on unhides its part.
    func flags(for site: SiteID) -> [String] {
        var f: [String] = []
        switch site {
        case .instagram:
            if igReels == .off { f.append("no-reels") }
            if igReels == .following { f.append("clips-following") }
            if !igExplore { f.append("no-explore") }
            if !igPosting { f.append("no-posting") }
            if !igSearch { f.append("no-search") }
            if !igNotifications { f.append("no-notifications") }
            if !igFeed { f.append("no-feed") }
            if igFeed && igFeedCaughtUp { f.append("feed-caughtup") }
            if igFeed && igFeedMax > 0 { f.append("feed-max-\(igFeedMax)") }
            if !igStories { f.append("no-stories") }
            if !igProfiles { f.append("no-profiles") }
            if !igSuggested { f.append("no-suggested") }
            if !igComments { f.append("no-comments") }
            if !igSaved { f.append("no-saved") }
            if !igNav { f.append("no-nav") }
        case .youtube:
            if ytShorts == .off { f.append("no-shorts") }
            if ytShorts == .following { f.append("clips-following") }
            if !ytHome { f.append("no-home") }
            if !ytSearch { f.append("no-search") }
            if !ytComments { f.append("no-comments") }
            if !ytUpNext { f.append("no-upnext") }
            if !ytAutoplay { f.append("no-autoplay") }
            if !ytLibrary { f.append("no-library") }
            if !ytCaptions { f.append("no-captions") }
            if !ytNav { f.append("no-nav") }
        default:
            let spec = site.spec
            for feature in spec.features + [SiteSpec.nav] where !isOn(feature.id, site) {
                f.append("no-\(feature.id)")
            }
        }
        return f
    }

    /// Plain sentences for Settings, built from the current switches.
    func blockedSummary(for site: SiteID) -> String {
        var parts: [String] = []
        switch site {
        case .instagram:
            parts.append(igFeed ? "Home shows only people you follow." : "Home goes to your inbox.")
            if igFeed {
                var limit: [String] = []
                if igFeedCaughtUp { limit.append("posts you have already seen") }
                if igFeedMax > 0 { limit.append("\(igFeedMax) posts") }
                if !limit.isEmpty { parts.append("The feed stops at " + limit.joined(separator: " or ") + ".") }
            }
            if !igExplore { parts.append("Explore is off.") }
            switch igReels {
            case .off: parts.append("A reel opens only from a DM, one at a time.")
            case .following: parts.append("Reels play only from people you follow, and stop after the last one.")
            case .all: parts.append("Reels are fully on.")
            }
            parts.append(igStories ? "Stories never jump to someone else's." : "Stories are off.")
            if !igProfiles { parts.append("Profiles are off.") }
            if !igSuggested { parts.append("\"Suggested for you\" is hidden.") }
            if !igComments { parts.append("Comments are hidden.") }
        case .youtube:
            parts.append(ytHome ? "Home recommendations are on." : "Home and trending go to Subscriptions.")
            switch ytShorts {
            case .off: parts.append("Shorts are hidden. A shared Short plays once as a normal video.")
            case .following: parts.append("Shorts play only from channels you subscribe to, and stop after the last one.")
            case .all: parts.append("Shorts are fully on.")
            }
            if !ytUpNext { parts.append("Up next and the end screen are hidden.") }
            if !ytAutoplay { parts.append("Autoplay is off.") }
            if !ytComments { parts.append("Comments are hidden.") }
            if !ytCaptions { parts.append("Captions are kept off.") }
            parts.append("Ads and \"open app\" prompts are always hidden.")
        default:
            let spec = site.spec
            let off = spec.features.filter { !isOn($0.id, site) }.map(\.title)
            parts.append(off.isEmpty ? "Everything is on." : "Off: " + off.joined(separator: ", ") + ".")
            parts.append("\"Open app\" prompts are always hidden.")
        }
        return parts.joined(separator: " ")
    }
}

/// Keeps the switches in UserDefaults and tells the app when they change.
@MainActor
final class FeatureStore: ObservableObject {
    static let key = "features.v1"

    @Published var features: Features {
        didSet {
            guard features != oldValue else { return }
            save()
            onChange?(oldValue, features)
        }
    }

    /// Called after a change, with the old and new switches.
    var onChange: ((Features, Features) -> Void)?

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(Features.self, from: data) {
            features = saved
        } else {
            features = .strict
        }
    }

    /// Every switch back to strict. The apps that are on stay on.
    func reset() {
        features = features.madeStrict
    }

    private func save() {
        if let data = try? JSONEncoder().encode(features) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
