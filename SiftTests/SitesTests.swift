import XCTest
@testable import Sift

/// The site table: every app's entry is complete and consistent, apps turn on
/// and off, and the table-driven router blocks what each switch names.
final class SitesTests: XCTestCase {
    private func u(_ s: String) -> URL { URL(string: s)! }

    private func with(_ change: (inout Features) -> Void) -> Features {
        var f = Features.strict
        change(&f)
        return f
    }

    /// Strict switches with one beta app turned on.
    private func on(_ site: SiteID, _ change: (inout Features) -> Void = { _ in }) -> Features {
        with { $0.setEnabled(site, true); change(&$0) }
    }

    private func go(_ url: String, _ site: SiteID, _ f: Features) -> RouteDecision {
        Router.decide(u(url), in: site, policy: RoutePolicy(features: f))
    }

    // MARK: The table

    func testEverySiteHasACompleteEntry() {
        XCTAssertEqual(SiteSpec.all.count, SiteID.allCases.count)
        for site in SiteID.allCases {
            let spec = site.spec
            XCTAssertEqual(spec.id, site)
            XCTAssertFalse(spec.name.isEmpty)
            XCTAssertFalse(spec.colors.isEmpty, spec.name)
            XCTAssertFalse(spec.pages.isEmpty, spec.name)
            XCTAssertFalse(spec.cookies.isEmpty, spec.name)
            XCTAssertNotNil(URL(string: spec.login), spec.name)
            XCTAssertNotNil(URL(string: spec.account), spec.name)
            XCTAssertEqual(Set(spec.pages.map(\.id)).count, spec.pages.count, "\(spec.name) page ids repeat")
            XCTAssertEqual(Set(spec.features.map(\.id)).count, spec.features.count, "\(spec.name) switch ids repeat")
            XCTAssertFalse(spec.features.contains { $0.id == SiteSpec.nav.id }, "\(spec.name) lists nav itself")
            for host in spec.hosts {
                XCTAssertEqual(Router.site(forHost: host), site, host)
                XCTAssertEqual(Router.site(forHost: "www." + host), site, host)
            }
        }
    }

    func testOnlyInstagramAndYouTubeAreOnAtFirst() {
        XCTAssertEqual(Features.strict.enabledSites, [.instagram, .youtube])
        XCTAssertEqual(SiteID.allCases.filter { !$0.spec.beta }, [.instagram, .youtube])
    }

    /// Pages, routes and switches of the table-driven sites name each other correctly.
    func testTableDrivenSitesAreConsistent() {
        for site in SiteID.allCases where site != .instagram && site != .youtube {
            let spec = site.spec
            let ids = Set(spec.features.map(\.id))
            for page in spec.pages {
                let needs = try? XCTUnwrap(page.needs, "\(spec.name) page \(page.id) has no switch")
                XCTAssertTrue(ids.contains(needs ?? ""), "\(spec.name) page \(page.id) needs an unknown switch")
                XCTAssertEqual(Router.site(forHost: page.start.host ?? ""), site, "\(spec.name) page \(page.id)")
                // A page's own address belongs to the page's switch, so
                // turning the switch off also blocks the address.
                XCTAssertEqual(Router.feature(for: page.start, in: spec), page.needs, "\(spec.name) page \(page.id)")
            }
            for route in spec.routes {
                XCTAssertTrue(ids.contains(route.feature), "\(spec.name) route for unknown switch \(route.feature)")
            }
            // The sign-in and account pages are never behind a switch.
            XCTAssertNil(Router.feature(for: spec.loginURL, in: spec), spec.name)
            XCTAssertNil(Router.feature(for: spec.accountURL, in: spec), spec.name)
        }
    }

    /// With everything on, every page loads. With everything off, every page
    /// address goes to the account page, and that page loads (no loop).
    func testAllOnAllowsAndAllOffLandsOnAccount() {
        for site in SiteID.allCases where site != .instagram && site != .youtube {
            let spec = site.spec
            let allOn = on(site) { f in spec.features.forEach { f.set($0.id, site, true) } }
            let allOff = on(site) { f in spec.features.forEach { f.set($0.id, site, false) } }
            XCTAssertEqual(allOn.pages(for: site).map(\.id), spec.pages.map(\.id), spec.name)
            XCTAssertEqual(allOff.pages(for: site).map(\.id), ["account"], spec.name)
            for page in spec.pages {
                XCTAssertEqual(go(page.url, site, allOn), .allow, "\(spec.name) \(page.id)")
                XCTAssertEqual(go(page.url, site, allOff), .redirect(spec.accountURL), "\(spec.name) \(page.id)")
            }
            XCTAssertEqual(go(spec.account, site, allOff), .allow, spec.name)
            XCTAssertEqual(go(spec.login, site, allOff), .allow, spec.name)
            // Strict: whatever the first page is, it loads.
            XCTAssertEqual(Router.decide(Router.start(for: site, features: on(site)), in: site,
                                         policy: RoutePolicy(features: on(site))), .allow, spec.name)
        }
    }

    func testFilterFilesCoverEverySite() {
        var expected = ["common.js", "swipe.js"]
        for site in SiteID.allCases { expected += ["\(site.rawValue).css", "\(site.rawValue).js"] }
        XCTAssertEqual(FilterUpdates.fileNames, expected)
        for name in FilterUpdates.fileNames {
            let parts = name.split(separator: ".").map(String.init)
            XCTAssertNotNil(Bundle.main.url(forResource: parts[0], withExtension: parts[1]), "\(name) is not in the app")
        }
    }

    // MARK: Apps on and off, order, saving

    func testAppsToggleAndOrder() {
        var f = Features.strict
        f.setEnabled(.reddit, true)
        f.setEnabled(.youtube, false)
        XCTAssertEqual(f.enabledSites, [.instagram, .reddit])
        XCTAssertEqual(SiftTab.visible(f), [.site(.instagram), .site(.reddit), .settings])
        // Back at the defaults nothing is stored.
        f.setEnabled(.reddit, false)
        f.setEnabled(.youtube, true)
        XCTAssertEqual(f, .strict)

        f.setEnabled(.x, true)
        let from = f.orderedSites.firstIndex(of: .x)!
        f.moveSites(from: IndexSet(integer: from), to: 0)
        XCTAssertEqual(f.enabledSites, [.x, .instagram, .youtube])
        f.moveSites(from: IndexSet(integer: 0), to: f.orderedSites.count)
        XCTAssertEqual(f.enabledSites, [.instagram, .youtube, .x])
    }

    func testAppsAndSiteSwitchesSurviveSaving() throws {
        var f = Features.strict
        f.setEnabled(.linkedin, true)
        f.set("feed", .linkedin, true)
        f.set("jobs", .linkedin, false)
        f.order = ["linkedin", "instagram", "nonsense"]
        let back = try JSONDecoder().decode(Features.self, from: JSONEncoder().encode(f))
        XCTAssertEqual(back, f)
        XCTAssertTrue(back.isOn("feed", .linkedin))
        XCTAssertFalse(back.isOn("jobs", .linkedin))
        XCTAssertEqual(back.enabledSites, [.linkedin, .instagram, .youtube])
    }

    /// Settings saved by a build from before the apps update.
    func testOldSavedSettingsLoad() throws {
        let old = Data(#"{"igFeed":true,"igReels":"following","ytShorts":"all","ytComments":false}"#.utf8)
        let f = try JSONDecoder().decode(Features.self, from: old)
        XCTAssertTrue(f.igFeed)
        XCTAssertEqual(f.igReels, .following)
        XCTAssertFalse(f.ytComments)
        XCTAssertEqual(f.enabledSites, [.instagram, .youtube])
        XCTAssertFalse(f.igSuggested)
        XCTAssertEqual(f.pages(for: .instagram).map(\.id), ["messages", "feed", "search", "reels", "notifications", "profile"])
    }

    func testSwitchFlags() {
        let f = on(.reddit)
        let flags = f.flags(for: .reddit)
        XCTAssertTrue(flags.contains("no-home"))
        XCTAssertTrue(flags.contains("no-nav"))
        XCTAssertFalse(flags.contains("no-comments"))
        XCTAssertFalse(on(.reddit) { $0.set("home", .reddit, true) }.flags(for: .reddit).contains("no-home"))
        XCTAssertFalse(on(.reddit) { $0.set("nav", .reddit, true) }.flags(for: .reddit).contains("no-nav"))
    }

    // MARK: Links between apps

    func testLinksToAnAppThatIsOffGoToSafari() {
        let link = "https://www.reddit.com/r/swift/comments/abc/title/"
        XCTAssertEqual(go(link, .instagram, .strict), .openExternal(u(link)))
        XCTAssertEqual(go(link, .instagram, on(.reddit)), .switchTab(.reddit, u(link)))
        XCTAssertEqual(go("https://x.com/someone/status/1", .youtube, on(.x)), .switchTab(.x, u("https://x.com/someone/status/1")))
    }

    func testSignInHostsStayInTheirTab() {
        XCTAssertEqual(go("https://accounts.google.com/o/oauth2/auth", .reddit, on(.reddit)), .allow)
        XCTAssertEqual(go("https://appleid.apple.com/auth/authorize", .x, on(.x)), .allow)
        XCTAssertEqual(go("https://www.google.com/accounts/SetSID", .reddit, on(.reddit)), .allow)
        XCTAssertEqual(go("https://www.google.com/search?q=x", .reddit, on(.reddit)),
                       .openExternal(u("https://www.google.com/search?q=x")))
        // Threads signs in with Instagram: only Instagram's sign-in pages load there.
        XCTAssertEqual(go("https://www.instagram.com/accounts/login/", .threads, on(.threads)), .allow)
        XCTAssertEqual(go("https://www.instagram.com/reels/", .threads, on(.threads)),
                       .switchTab(.instagram, u("https://www.instagram.com/reels/")))
    }

    func testOutboundLinkWrappers() {
        let f = on(.reddit) { $0.setEnabled(.linkedin, true); $0.setEnabled(.facebook, true) }
        XCTAssertEqual(go("https://out.reddit.com/t3_x?url=https%3A%2F%2Fexample.com%2Fa", .reddit, f),
                       .openExternal(u("https://example.com/a")))
        XCTAssertEqual(go("https://www.linkedin.com/redir/redirect?url=https%3A%2F%2Fexample.com%2Fb", .linkedin, f),
                       .openExternal(u("https://example.com/b")))
        XCTAssertEqual(go("https://l.facebook.com/l.php?u=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3Dabc", .facebook, f),
                       .switchTab(.youtube, u("https://www.youtube.com/watch?v=abc")))
    }

    // MARK: Route patterns

    func testPatterns() {
        func m(_ pattern: String, _ path: String, reserved: Set<String> = []) -> Bool {
            Router.matches(pattern, Router.segments(u("https://example.com" + path)), reserved: reserved)
        }
        XCTAssertTrue(m("/", "/"))
        XCTAssertFalse(m("/", "/home"))
        XCTAssertTrue(m("/explore", "/explore"))
        XCTAssertTrue(m("/explore", "/Explore/tabs/for-you"))
        XCTAssertFalse(m("/explore", "/explorer"))
        XCTAssertTrue(m("/r/*$", "/r/swift/"))
        XCTAssertFalse(m("/r/*$", "/r/swift/comments/abc"))
        XCTAssertTrue(m("/r/*/submit", "/r/swift/submit"))
        XCTAssertTrue(m("/:user$", "/someone", reserved: ["home"]))
        XCTAssertFalse(m("/:user$", "/home", reserved: ["home"]))
        XCTAssertFalse(m("/:user$", "/someone/status/1", reserved: ["home"]))
        XCTAssertTrue(m("/**", "/anything/at/all"))
        XCTAssertTrue(m("/**", "/"))
    }

    // MARK: Each new site, a few of its switches

    func testReddit() {
        let home = RouteDecision.redirect(u("https://www.reddit.com/search/"))  // first page that is on
        let f = on(.reddit)
        XCTAssertEqual(go("https://www.reddit.com/", .reddit, f), home)
        XCTAssertEqual(go("https://www.reddit.com/r/popular/", .reddit, f), home)
        XCTAssertEqual(go("https://www.reddit.com/r/all/top/", .reddit, f), home)
        XCTAssertEqual(go("https://www.reddit.com/submit", .reddit, f), home)
        XCTAssertEqual(go("https://www.reddit.com/r/swift/submit", .reddit, f), home)
        XCTAssertEqual(go("https://www.reddit.com/r/swift/", .reddit, f), .allow)
        XCTAssertEqual(go("https://www.reddit.com/r/swift/comments/abc/title/", .reddit, f), .allow)
        XCTAssertEqual(go("https://chat.reddit.com/room/1", .reddit, f), .allow)
        XCTAssertEqual(go("https://www.reddit.com/user/someone/", .reddit, f), .allow)
        XCTAssertEqual(go("https://www.reddit.com/", .reddit, on(.reddit) { $0.set("home", .reddit, true) }), .allow)
        let noSubs = on(.reddit) { $0.set("communities", .reddit, false); $0.set("chat", .reddit, false) }
        XCTAssertEqual(go("https://www.reddit.com/r/swift/", .reddit, noSubs), home)
        // A post someone sent still opens.
        XCTAssertEqual(go("https://www.reddit.com/r/swift/comments/abc/title/", .reddit, noSubs), .allow)
        XCTAssertEqual(go("https://chat.reddit.com/room/1", .reddit, noSubs), home)
    }

    func testLinkedIn() {
        let f = on(.linkedin)
        let messages = RouteDecision.redirect(u("https://www.linkedin.com/messaging/"))
        XCTAssertEqual(go("https://www.linkedin.com/feed/", .linkedin, f), messages)
        XCTAssertEqual(go("https://www.linkedin.com/", .linkedin, f), messages)
        XCTAssertEqual(go("https://www.linkedin.com/news/story/x/", .linkedin, f), messages)
        XCTAssertEqual(go("https://www.linkedin.com/games/", .linkedin, f), messages)
        XCTAssertEqual(go("https://www.linkedin.com/messaging/thread/1/", .linkedin, f), .allow)
        XCTAssertEqual(go("https://www.linkedin.com/jobs/view/1/", .linkedin, f), .allow)
        XCTAssertEqual(go("https://www.linkedin.com/in/someone/", .linkedin, f), .allow)
        // One post, sent to you: not the feed.
        XCTAssertEqual(go("https://www.linkedin.com/feed/update/urn:li:activity:1/", .linkedin, f), .allow)
        XCTAssertEqual(go("https://www.linkedin.com/posts/someone_x-activity-1", .linkedin, f), .allow)
        XCTAssertEqual(go("https://www.linkedin.com/feed/", .linkedin, on(.linkedin) { $0.set("feed", .linkedin, true) }), .allow)
        XCTAssertEqual(go("https://www.linkedin.com/in/someone/", .linkedin, on(.linkedin) { $0.set("profiles", .linkedin, false) }), messages)
    }

    func testX() {
        let f = on(.x)
        let search = RouteDecision.redirect(u("https://x.com/search"))
        XCTAssertEqual(go("https://x.com/home", .x, f), search)
        XCTAssertEqual(go("https://x.com/", .x, f), search)
        XCTAssertEqual(go("https://x.com/explore/tabs/trending", .x, f), search)
        XCTAssertEqual(go("https://x.com/i/trends", .x, f), search)
        XCTAssertEqual(go("https://x.com/compose/post", .x, f), search)
        XCTAssertEqual(go("https://x.com/i/communities/1", .x, f), search)
        XCTAssertEqual(go("https://x.com/messages/1-2", .x, f), .allow)
        XCTAssertEqual(go("https://x.com/someone", .x, f), .allow)
        XCTAssertEqual(go("https://x.com/someone/status/1", .x, f), .allow)
        XCTAssertEqual(go("https://x.com/settings/account", .x, f), .allow)
        XCTAssertEqual(go("https://twitter.com/home", .x, f), search)
        let noProfiles = on(.x) { $0.set("profiles", .x, false) }
        XCTAssertEqual(go("https://x.com/someone", .x, noProfiles), search)
        XCTAssertEqual(go("https://x.com/someone/status/1", .x, noProfiles), .allow)
        XCTAssertEqual(go("https://x.com/home", .x, on(.x) { $0.set("home", .x, true) }), .allow)
    }

    func testFacebook() {
        let f = on(.facebook)
        let messages = RouteDecision.redirect(u("https://www.facebook.com/messages/"))
        XCTAssertEqual(go("https://m.facebook.com/", .facebook, f), messages)
        XCTAssertEqual(go("https://m.facebook.com/reel/123", .facebook, f), messages)
        XCTAssertEqual(go("https://m.facebook.com/watch/", .facebook, f), messages)
        XCTAssertEqual(go("https://m.facebook.com/marketplace/item/1", .facebook, f), messages)
        XCTAssertEqual(go("https://m.facebook.com/stories/1/", .facebook, f), messages)
        XCTAssertEqual(go("https://m.facebook.com/groups/1/", .facebook, f), .allow)
        XCTAssertEqual(go("https://www.facebook.com/messages/t/1", .facebook, f), .allow)
        XCTAssertEqual(go("https://www.messenger.com/t/1", .facebook, f), .allow)
        XCTAssertEqual(go("https://m.facebook.com/someone", .facebook, f), .allow)
        XCTAssertEqual(go("https://m.facebook.com/login/", .facebook, f), .allow)
        let noMessages = on(.facebook) { $0.set("messages", .facebook, false) }
        XCTAssertEqual(go("https://www.messenger.com/t/1", .facebook, noMessages),
                       .redirect(u("https://m.facebook.com/groups/feed/")))
    }

    func testShortShareLinksAlwaysOpen() {
        // One path segment looks like a profile name, but these are shared videos and pins.
        var tiktok = on(.tiktok)
        tiktok.set("profiles", .tiktok, false)
        XCTAssertEqual(go("https://vm.tiktok.com/ZMabc/", .tiktok, tiktok), .allow)
        XCTAssertNotEqual(go("https://www.tiktok.com/@someone", .tiktok, tiktok), .allow)
        var pinterest = on(.pinterest)
        pinterest.set("profiles", .pinterest, false)
        XCTAssertEqual(go("https://pin.it/abc", .pinterest, pinterest), .allow)
        XCTAssertEqual(go("https://fb.watch/abc/", .facebook, on(.facebook)), .allow)
    }

    func testGoogleSignInHopStaysInTab() {
        XCTAssertEqual(go("https://accounts.youtube.com/accounts/SetSID?ssdc=1", .reddit, on(.reddit)), .allow)
    }

    func testTikTok() {
        let f = on(.tiktok)
        let messages = RouteDecision.redirect(u("https://www.tiktok.com/messages"))
        XCTAssertEqual(go("https://www.tiktok.com/", .tiktok, f), messages)
        XCTAssertEqual(go("https://www.tiktok.com/foryou", .tiktok, f), messages)
        XCTAssertEqual(go("https://www.tiktok.com/following", .tiktok, f), messages)
        XCTAssertEqual(go("https://www.tiktok.com/explore", .tiktok, f), messages)
        XCTAssertEqual(go("https://www.tiktok.com/live", .tiktok, f), messages)
        XCTAssertEqual(go("https://www.tiktok.com/@someone/live", .tiktok, f), messages)
        XCTAssertEqual(go("https://www.tiktok.com/@someone", .tiktok, f), .allow)
        // A video someone sent still opens.
        XCTAssertEqual(go("https://www.tiktok.com/@someone/video/123", .tiktok, f), .allow)
        XCTAssertEqual(go("https://www.tiktok.com/@someone/video/123", .tiktok, on(.tiktok) { $0.set("profiles", .tiktok, false) }), .allow)
        XCTAssertEqual(go("https://www.tiktok.com/following", .tiktok, on(.tiktok) { $0.set("following", .tiktok, true) }), .allow)
    }

    func testThreads() {
        let f = on(.threads)
        let search = RouteDecision.redirect(u("https://www.threads.com/search"))
        XCTAssertEqual(go("https://www.threads.com/", .threads, f), search)
        XCTAssertEqual(go("https://www.threads.net/", .threads, f), search)
        XCTAssertEqual(go("https://www.threads.com/following", .threads, f), search)
        XCTAssertEqual(go("https://www.threads.com/@someone", .threads, f), .allow)
        XCTAssertEqual(go("https://www.threads.com/@someone/post/abc", .threads, f), .allow)
        XCTAssertEqual(go("https://www.threads.com/activity", .threads, f), .allow)
        XCTAssertEqual(go("https://www.threads.com/following", .threads, on(.threads) { $0.set("following", .threads, true) }), .allow)
    }

    func testSnapchat() {
        let f = on(.snapchat)
        let chat = RouteDecision.redirect(u("https://www.snapchat.com/web/"))
        XCTAssertEqual(go("https://www.snapchat.com/spotlight", .snapchat, f), chat)
        XCTAssertEqual(go("https://www.snapchat.com/spotlight/abc", .snapchat, f), chat)
        XCTAssertEqual(go("https://www.snapchat.com/discover", .snapchat, f), chat)
        XCTAssertEqual(go("https://www.snapchat.com/web/", .snapchat, f), .allow)
        XCTAssertEqual(go("https://accounts.snapchat.com/accounts/v2/login", .snapchat, f), .allow)
        XCTAssertEqual(go("https://www.snapchat.com/spotlight", .snapchat, on(.snapchat) { $0.set("spotlight", .snapchat, true) }), .allow)
        XCTAssertTrue(SiteID.snapchat.spec.desktop)
        XCTAssertNotEqual(Site.userAgent(for: .snapchat), Site.userAgent(for: .instagram))
    }

    func testPinterest() {
        let f = on(.pinterest)
        let search = RouteDecision.redirect(u("https://www.pinterest.com/search/"))
        XCTAssertEqual(go("https://www.pinterest.com/", .pinterest, f), search)
        XCTAssertEqual(go("https://www.pinterest.com/ideas/", .pinterest, f), search)
        XCTAssertEqual(go("https://www.pinterest.com/today/", .pinterest, f), search)
        XCTAssertEqual(go("https://www.pinterest.com/shopping/", .pinterest, f), search)
        XCTAssertEqual(go("https://www.pinterest.com/pin/123/", .pinterest, f), .allow)
        XCTAssertEqual(go("https://www.pinterest.com/someone/", .pinterest, f), .allow)
        XCTAssertEqual(go("https://www.pinterest.com/someone/recipes/", .pinterest, f), .allow)
        XCTAssertEqual(go("https://www.pinterest.com/search/pins/?q=cake", .pinterest, f), .allow)
        XCTAssertEqual(go("https://www.pinterest.com/pin/123/", .pinterest, on(.pinterest) { $0.set("profiles", .pinterest, false) }), .allow)
        XCTAssertEqual(go("https://www.pinterest.com/someone/", .pinterest, on(.pinterest) { $0.set("profiles", .pinterest, false) }), search)
    }

    func testTwitch() {
        let f = on(.twitch)
        let following = RouteDecision.redirect(u("https://m.twitch.tv/directory/following"))
        XCTAssertEqual(go("https://m.twitch.tv/", .twitch, f), following)
        XCTAssertEqual(go("https://m.twitch.tv/directory", .twitch, f), following)
        XCTAssertEqual(go("https://m.twitch.tv/directory/category/chess", .twitch, f), following)
        XCTAssertEqual(go("https://m.twitch.tv/directory/following", .twitch, f), .allow)
        XCTAssertEqual(go("https://m.twitch.tv/directory/following/live", .twitch, f), .allow)
        XCTAssertEqual(go("https://m.twitch.tv/somechannel", .twitch, f), .allow)
        XCTAssertEqual(go("https://m.twitch.tv/somechannel/clips", .twitch, f), following)
        XCTAssertEqual(go("https://clips.twitch.tv/SomeClip", .twitch, f), following)
        XCTAssertEqual(go("https://www.twitch.tv/login", .twitch, f), .allow)
        XCTAssertEqual(go("https://m.twitch.tv/somechannel/clips", .twitch, on(.twitch) { $0.set("clips", .twitch, true) }), .allow)
    }
}
