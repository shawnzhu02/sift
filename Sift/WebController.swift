import SwiftUI
import UIKit
import WebKit

/// The bottom bar's tabs: one per app that is on, in the user's order, then Settings.
enum SiftTab: Hashable, Identifiable {
    case site(SiteID)
    case settings

    var id: String {
        switch self {
        case .site(let site): return site.rawValue
        case .settings: return "settings"
        }
    }

    var title: String {
        switch self {
        case .site(let site): return site.spec.name
        case .settings: return "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .site(let site): return site.spec.symbol
        case .settings: return "gearshape.fill"
        }
    }

    static func visible(_ f: Features) -> [SiftTab] {
        f.enabledSites.map(SiftTab.site) + [.settings]
    }
}

/// One web view's job: one page of one site (Instagram's Messages, YouTube's
/// Shorts). Each has its own web view; they share one cookie store, so you
/// sign in once per site.
struct WebRole: Hashable {
    let site: SiteID
    /// A `SitePage.id` from the site's table.
    let page: String

    init(_ site: SiteID, _ page: String) {
        self.site = site
        self.page = page
    }

    static let messages = WebRole(.instagram, "messages")
    static let feed = WebRole(.instagram, "feed")
    static let reels = WebRole(.instagram, "reels")
    static let profile = WebRole(.instagram, "profile")
    static let subscriptions = WebRole(.youtube, "subscriptions")
    static let shorts = WebRole(.youtube, "shorts")
}

/// Your own Instagram username, learned from the page (instagram.js) and kept
/// between launches. The Profile page starts on it.
enum InstagramMe {
    static let key = "instagram.me"

    static func valid(_ name: String) -> Bool {
        (1...30).contains(name.count) && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "_") }
    }

    static var username: String? {
        get {
            guard let name = UserDefaults.standard.string(forKey: key), valid(name) else { return nil }
            return name
        }
        set {
            if let name = newValue, valid(name) {
                UserDefaults.standard.set(name, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }

    static func profileURL(_ name: String) -> URL {
        URL(string: "https://www.instagram.com/\(name)/")!
    }
}

/// Owns the web views (so they survive tab switches), the switches, the
/// following-only clip lists, the current tab and each app's current page.
@MainActor
final class WebStore: ObservableObject {
    @Published var tab: SiftTab = .site(.instagram)
    /// The page each app's tab is on. A site not listed is on its first page.
    @Published private(set) var page: [SiteID: String] = [:]
    /// Pages that have been opened. A web view is made the first time its
    /// page is shown, not at launch.
    @Published private(set) var opened: Set<WebRole> = []
    /// A short note shown over the page (for example, the end of your clips).
    @Published var note: String?
    /// Set when new filters arrived this session; Settings re-reads its status.
    @Published var filtersUpdated = false

    let features: FeatureStore
    let clips: ClipAllowlist
    private(set) var controllers: [WebRole: WebController] = [:]
    /// Opened pages, least recently shown first.
    private var recent: [WebRole] = []
    private var hideNote: Task<Void, Never>?
    private var memoryObserver: NSObjectProtocol?

    /// How many pages stay loaded after a memory warning.
    static let keptOnMemoryWarning = 2

    init() {
        let features = FeatureStore()
        self.features = features
        self.clips = ClipAllowlist()
        if let first = features.features.enabledSites.first {
            tab = .site(first)
        } else {
            tab = .settings
        }
        features.onChange = { [weak self] old, new in self?.featuresChanged(from: old, to: new) }
        memoryObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.trim() }
        }
        touchCurrent()
    }

    var visibleTabs: [SiftTab] { SiftTab.visible(features.features) }

    // MARK: Pages

    func pages(for site: SiteID) -> [SitePage] {
        features.features.pages(for: site)
    }

    /// The page a site's tab is on: the one last picked if it still exists,
    /// otherwise the site's first page.
    func currentPage(_ site: SiteID) -> SitePage {
        let pages = pages(for: site)
        return pages.first { $0.id == page[site] } ?? pages[0]
    }

    func role(for site: SiteID) -> WebRole {
        WebRole(site, currentPage(site).id)
    }

    /// The page on screen, if the current tab is an app.
    var currentRole: WebRole? {
        if case .site(let site) = tab { return role(for: site) }
        return nil
    }

    /// The web view for a page, made on first use.
    func controller(_ role: WebRole) -> WebController {
        if let existing = controllers[role] { return existing }
        let controller = WebController(role: role, features: features.features)
        controller.store = self
        controllers[role] = controller
        return controller
    }

    /// Marks the page on screen as opened and most recently used.
    private func touchCurrent() {
        guard let role = currentRole else { return }
        recent.removeAll { $0 == role }
        recent.append(role)
        if !opened.contains(role) { opened.insert(role) }
    }

    /// Drops a page's web view. It loads again the next time it is shown.
    private func close(_ role: WebRole) {
        controllers[role] = nil
        recent.removeAll { $0 == role }
        opened.remove(role)
    }

    /// Memory is short: keep only the most recently shown pages.
    private func trim() {
        let keep = Set(recent.suffix(Self.keptOnMemoryWarning))
        for role in Array(controllers.keys) where !keep.contains(role) { close(role) }
    }

    func policy(for site: SiteID) -> RoutePolicy {
        RoutePolicy(features: features.features, clips: clips.list(site), me: site == .instagram ? InstagramMe.username : nil)
    }

    /// Where a role's page starts.
    func start(for role: WebRole) -> URL {
        let f = features.features
        if role == .reels, f.igReels == .following {
            if let first = clips.list(.instagram).ids.first { return Router.reelURL(first) }
            return Router.instagramFollowing
        }
        if role == .shorts, f.ytShorts == .following {
            if let first = clips.list(.youtube).ids.first { return Router.shortURL(first) }
            return Router.youtubeSubscriptions
        }
        if role == .profile, let me = InstagramMe.username {
            return InstagramMe.profileURL(me)
        }
        let pages = f.pages(for: role.site)
        return (pages.first { $0.id == role.page } ?? pages[0]).start
    }

    /// instagram.js found your username. The Profile page moves to your profile.
    func learned(me name: String) {
        guard InstagramMe.valid(name), InstagramMe.username != name else { return }
        InstagramMe.username = name
        controllers[.profile]?.goHome()
    }

    // MARK: Moving around

    /// A swipe: one page left (-1) or right (+1) inside the app, then on to
    /// the next tab. No wrap-around.
    func step(_ delta: Int) {
        if case .site(let site) = tab {
            let pages = pages(for: site)
            let i = pages.firstIndex(of: currentPage(site)) ?? 0
            if pages.indices.contains(i + delta) {
                page[site] = pages[i + delta].id
                touchCurrent()
                return
            }
        }
        let tabs = visibleTabs
        guard let i = tabs.firstIndex(of: tab) else { tab = tabs[0]; touchCurrent(); return }
        guard tabs.indices.contains(i + delta) else { return }
        tab = tabs[i + delta]
        touchCurrent()
    }

    /// Tapping the current tab again takes its page back to the start.
    func select(_ target: SiftTab) {
        if target == tab, let role = currentRole {
            controller(role).goHome()
        }
        tab = target
        touchCurrent()
    }

    /// Picks a page inside an app. Picking the current one takes it back to its start.
    func select(page id: String, in site: SiteID) {
        if currentPage(site).id == id {
            controller(role(for: site)).goHome()
        } else {
            page[site] = id
        }
        touchCurrent()
    }

    /// Opens a link that came from another page, in its app's current page.
    func openShared(_ url: URL, in site: SiteID) {
        tab = .site(site)
        touchCurrent()
        controller(role(for: site)).loadShared(url)
    }

    func open(_ url: URL, in site: SiteID) {
        tab = .site(site)
        touchCurrent()
        controller(role(for: site)).load(url)
    }

    /// Opens the site's login page on its own page.
    func connect(_ site: SiteID) {
        open(Router.loginURL(for: site), in: site)
    }

    func show(note text: String) {
        note = text
        hideNote?.cancel()
        hideNote = Task {
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            note = nil
        }
    }

    /// Clears cookies and site data for every page (signs out of everything).
    func signOutEverywhere() {
        let store = WKWebsiteDataStore.default()
        InstagramMe.username = nil
        store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {
            Task { @MainActor in
                self.controllers.values.forEach { $0.reset() }
            }
        }
    }

    /// Looks for new filters (see FilterUpdates). New ones apply from the
    /// next page load, so nothing reloads under the user.
    func checkFilterUpdates(force: Bool = false) async {
        guard await FilterUpdates.refresh(force: force) else { return }
        controllers.values.forEach { $0.loadScripts(features.features) }
        filtersUpdated = true
    }

    private func featuresChanged(from old: Features, to new: Features) {
        for (role, controller) in controllers {
            // An app turned off, or a page whose switch went off: drop its web view.
            guard new.isEnabled(role.site), new.pages(for: role.site).contains(where: { $0.id == role.page }) else {
                close(role)
                continue
            }
            // Rebuild every page's scripts, but reload only the pages whose flags
            // changed (flipping a YouTube switch must not reload an open DM).
            if Site.flags(for: role, features: old) == Site.flags(for: role, features: new) {
                controller.loadScripts(new)
            } else {
                controller.apply(features: new)
            }
        }
        if !visibleTabs.contains(tab) { tab = .settings }
        touchCurrent()
    }
}

/// One filtered web view. Every main-frame load and every in-page URL change
/// goes through `Router.decide`.
@MainActor
final class WebController: NSObject, ObservableObject {
    let role: WebRole
    var site: SiteID { role.site }
    let webView: WKWebView
    weak var store: WebStore?

    /// The page's background color, for the status bar and home indicator strips.
    @Published private(set) var pageColor = Color(.systemBackground)

    /// Last URL the router allowed in this tab.
    private var lastAllowed: URL?
    /// The next navigation came from a link shared in the other tab.
    private var sharedPending = false
    /// When the last few redirects happened, to spot Sift and the site sending each other back and forth.
    private var redirectTimes: [Date] = []
    /// A redirect loop was just stopped: no more redirects until this time.
    private var redirectsOffUntil = Date.distantPast

    init(role: WebRole, features: Features) {
        self.role = role

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        let content = WKUserContentController()
        config.userContentController = content

        webView = WKWebView(frame: .zero, configuration: config)
        super.init()

        webView.customUserAgent = Site.userAgent(for: role.site)
        webView.allowsBackForwardNavigationGestures = true
        webView.navigationDelegate = self
        webView.uiDelegate = self

        content.add(WeakScriptHandler(self), name: "sift")
        Site.userScripts(for: role, features: features).forEach(content.addUserScript)

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pullToRefresh(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh
    }

    func loadStartIfNeeded() {
        guard webView.url == nil else { return }
        #if DEBUG
        if role == .messages, TestPage.isActive {
            webView.loadHTMLString(TestPage.html, baseURL: Router.instagramInbox)
            return
        }
        #endif
        goHome()
    }

    func load(_ url: URL) {
        webView.load(URLRequest(url: url))
    }

    func loadShared(_ url: URL) {
        sharedPending = true
        load(url)
    }

    func goHome() {
        load(store?.start(for: role) ?? Router.start(for: site))
    }

    /// What the page calls the accounts you follow, for the end-of-clips note.
    private var followedName: String {
        site == .instagram ? "people you follow" : "your subscriptions"
    }

    /// New switches: swap the page scripts and reload an open page.
    func apply(features: Features) {
        loadScripts(features)
        guard webView.url != nil else { return }
        lastAllowed = nil
        goHome()
    }

    /// Swaps in fresh scripts without reloading; they apply on the next page load.
    func loadScripts(_ features: Features) {
        let content = webView.configuration.userContentController
        content.removeAllUserScripts()
        Site.userScripts(for: role, features: features).forEach(content.addUserScript)
    }

    func reset() {
        lastAllowed = nil
        sharedPending = false
        goHome()
    }

    @objc private func pullToRefresh(_ sender: UIRefreshControl) {
        webView.reload()
        sender.endRefreshing()
    }

    private var context: RouteContext {
        RouteContext(previous: lastAllowed, fromSharedLink: sharedPending)
    }

    private var policy: RoutePolicy {
        store?.policy(for: site) ?? RoutePolicy()
    }

    /// Decides a URL, and says so when a following-only swipe hits the end.
    private func decide(_ url: URL) -> RouteDecision {
        let decision = Router.decide(url, in: site, context: context, policy: policy)
        if case .redirect(let target) = decision, target == lastAllowed,
           policy.features.clips(site) == .following,
           let id = Router.clipID(url), let last = lastAllowed, Router.clipID(last) != nil, Router.clipID(last) != id {
            store?.show(note: "That's all from \(followedName)")
        }
        return decision
    }

    /// Acts on a non-allow decision.
    /// `inPage` is true when the page already changed its URL with the History API,
    /// so a redirect must replace the current history entry.
    /// `userTap` is true only for link taps. Leaving the tab (other tab or Safari)
    /// needs one, so a page can't push you out on its own.
    private func apply(_ decision: RouteDecision, inPage: Bool, userTap: Bool = false) {
        switch decision {
        case .allow, .block:
            break
        case .switchTab, .openExternal:
            guard userTap, !inPage else { return }
            leave(decision)
        case .redirect(let target):
            // A site can send the page Sift allows straight to one it blocks (X's empty search
            // goes to Explore), and Sift would send it back, forever. After five redirects in
            // eight seconds, stop on the site's account page and leave it be for a while.
            let now = Date()
            guard now >= redirectsOffUntil else { return }
            redirectTimes = redirectTimes.filter { now.timeIntervalSince($0) < 8 } + [now]
            if redirectTimes.count >= 5 {
                redirectTimes = []
                redirectsOffUntil = now.addingTimeInterval(10)
                load(site.spec.accountURL)
                return
            }
            if inPage, let literal = jsString(target.absoluteString) {
                webView.evaluateJavaScript("location.replace(\(literal));", completionHandler: nil)
            } else {
                load(target)
            }
        }
    }

    private func leave(_ decision: RouteDecision) {
        switch decision {
        case .switchTab(let other, let target):
            store?.openShared(target, in: other)
        case .openExternal(let target):
            UIApplication.shared.open(target)
        default:
            break
        }
    }

    private func allow(_ url: URL) {
        lastAllowed = url
        sharedPending = false
    }

    private func jsString(_ s: String) -> String? {
        guard let data = try? JSONEncoder().encode(s) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Background color reported by common.js.
    fileprivate func colorReported(_ value: String) {
        if let color = CSSColor.color(value) { pageColor = color }
    }

    /// Swipe reported by swipe.js.
    fileprivate func swipeReported(_ dir: String) {
        store?.step(dir == "next" ? 1 : -1)
    }

    /// Clip ids from a following-only page, reported by the site script.
    fileprivate func clipsReported(_ ids: [String]) {
        store?.clips.add(ids, for: site)
    }

    /// Your own username, reported by instagram.js.
    fileprivate func meReported(_ name: String) {
        guard site == .instagram else { return }
        store?.learned(me: name)
    }

    /// In-page URL change reported by common.js.
    fileprivate func pageReported(_ url: URL) {
        guard url != lastAllowed else { return }
        let decision = decide(url)
        if decision == .allow {
            allow(url)
        } else {
            apply(decision, inPage: true)
        }
    }
}

extension WebController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .allow }
        // Only route top-level pages. Iframes (players, login widgets) load freely.
        if let frame = action.targetFrame, !frame.isMainFrame {
            return .allow
        }
        let decision = decide(url)
        if decision == .allow {
            allow(url)
            return .allow
        }
        // Act after WebKit has cancelled this navigation.
        let userTap = action.navigationType == .linkActivated
        DispatchQueue.main.async { self.apply(decision, inPage: false, userTap: userTap) }
        return .cancel
    }
}

extension WebController: WKUIDelegate {
    /// `target=_blank` links: open them in this same view, through the router.
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = action.request.url {
            let decision = decide(url)
            if decision == .allow {
                load(url)
            } else {
                apply(decision, inPage: false, userTap: action.navigationType == .linkActivated)
            }
        }
        return nil
    }
}

/// Breaks the retain cycle between WKUserContentController and its handler.
private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: WebController?

    init(_ target: WebController) { self.target = target }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any] else { return }
        switch body["type"] as? String {
        case "color":
            guard let value = body["value"] as? String else { return }
            Task { @MainActor in self.target?.colorReported(value) }
        case "swipe":
            guard let dir = body["dir"] as? String else { return }
            Task { @MainActor in self.target?.swipeReported(dir) }
        case "clips":
            guard let ids = body["ids"] as? [String] else { return }
            let clean = ids.filter { id in id.count <= 64 && id.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" } }
            Task { @MainActor in self.target?.clipsReported(clean) }
        case "me":
            guard let name = body["user"] as? String else { return }
            Task { @MainActor in self.target?.meReported(name) }
        default:
            guard let href = body["href"] as? String, let url = URL(string: href) else { return }
            Task { @MainActor in self.target?.pageReported(url) }
        }
    }
}

/// SwiftUI wrapper. The web view itself lives in WebController.
struct WebTab: UIViewRepresentable {
    let controller: WebController

    func makeUIView(context: Context) -> WKWebView {
        controller.loadStartIfNeeded()
        let webView = controller.webView
        // The web view sits inside the safe area with no content insets. Insets made
        // taps on Instagram's fixed layouts land one row below the finger. The
        // strips above and below are painted natively in the page's color.
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.underPageBackgroundColor = nil  // nil = use the page's own background color
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
