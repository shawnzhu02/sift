import SwiftUI
import WebKit

/// Tracks which sites are signed in, by watching the shared cookie store
/// every web view uses. Each site's table names its "signed in" cookie.
@MainActor
final class AccountStatus: NSObject, ObservableObject {
    @Published private(set) var connected: Set<SiteID> = []
    /// Set when a site becomes connected, for a short toast.
    @Published var justConnected: SiteID?

    private let cookies = WKWebsiteDataStore.default().httpCookieStore
    private var loaded = false

    override init() {
        super.init()
        cookies.add(self)
        refresh()
    }

    func isConnected(_ site: SiteID) -> Bool {
        connected.contains(site)
    }

    func allConnected(_ sites: [SiteID]) -> Bool {
        sites.allSatisfy { connected.contains($0) }
    }

    func refresh() {
        cookies.getAllCookies { [weak self] all in
            Task { @MainActor in self?.update(all) }
        }
    }

    private func update(_ all: [HTTPCookie]) {
        let found = Set(SiteID.allCases.filter { Self.signedIn($0.spec, all, now: Date()) })
        // Only celebrate changes after the first read (not on app launch).
        if loaded, let new = SiteID.allCases.first(where: { found.contains($0) && !connected.contains($0) }) {
            justConnected = new
        }
        loaded = true
        if found != connected { connected = found }
    }

    /// True when a live cookie the site's table names is in the store.
    static func signedIn(_ spec: SiteSpec, _ all: [HTTPCookie], now: Date) -> Bool {
        all.contains { c in
            let d = c.domain.lowercased()
            let live = c.expiresDate.map { $0 > now } ?? true
            guard live, spec.cookies.contains(c.name) else { return false }
            if let value = spec.cookieValue, c.value != value { return false }
            return spec.cookieDomains.contains { d == $0 || d.hasSuffix("." + $0) }
        }
    }
}

extension AccountStatus: WKHTTPCookieStoreObserver {
    nonisolated func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
        Task { @MainActor in self.refresh() }
    }
}

/// First-run screen: connect the accounts of the apps that are on and learn the swipe.
struct ConnectView: View {
    @EnvironmentObject private var store: WebStore
    @EnvironmentObject private var accounts: AccountStatus
    var dismiss: () -> Void

    private var sites: [SiteID] { store.features.features.enabledSites }

    var body: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 12)

            VStack(spacing: 8) {
                Image(systemName: "line.3.horizontal.decrease.circle.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(.tint)
                Text("Welcome to Sift")
                    .font(.largeTitle.bold())
                Text("Just your DMs and your subscriptions.")
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 12) {
                ForEach(sites) { site in
                    ConnectCard(site: site) { connect(site) }
                }
            }

            VStack(alignment: .leading, spacing: 14) {
                Tip(symbol: "key.fill",
                    text: "Tap the password box, then **Passwords** above the keyboard. Face ID fills in your saved password.")
                Tip(symbol: "hand.draw.fill",
                    text: "Use the tabs at the bottom (or swipe left and right) to switch pages. Turn on more apps, and more of each app, in **Settings**.")
                Tip(symbol: "checkmark.shield.fill",
                    text: "You log in once. Sift remembers you.")
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

            Spacer()

            Button(action: dismiss) {
                Text(accounts.allConnected(sites) ? "Done" : "Skip for now")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    private func connect(_ site: SiteID) {
        store.connect(site)
        dismiss()
    }
}

/// One account row with its status and a Connect button.
struct ConnectCard: View {
    @EnvironmentObject private var accounts: AccountStatus
    let site: SiteID
    var action: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            SiteBadge(site: site)
            VStack(alignment: .leading, spacing: 2) {
                Text(site.spec.name).font(.headline)
                Text(accounts.isConnected(site) ? "Connected" : "Not connected")
                    .font(.subheadline)
                    .foregroundStyle(accounts.isConnected(site) ? AnyShapeStyle(Color.green) : AnyShapeStyle(.secondary))
            }
            Spacer()
            if accounts.isConnected(site) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.green)
            } else {
                Button("Connect", action: action)
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// The site's logo, tinted by the foreground style around it. Falls back to
/// the site's SF Symbol if the image is missing.
struct SiteLogo: View {
    let site: SiteID
    var size: CGFloat = 22

    var body: some View {
        if UIImage(named: site.spec.logo) != nil {
            Image(site.spec.logo)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(systemName: site.spec.symbol)
                .font(.system(size: size * 0.85, weight: .semibold))
                .frame(width: size, height: size)
        }
    }
}

/// Small colored square with the site's logo.
struct SiteBadge: View {
    let site: SiteID
    var size: CGFloat = 40

    /// The site's color from its table: flat for one, a gradient for more.
    private var fill: AnyShapeStyle {
        let colors = site.spec.colors.map { hex in
            Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
        }
        if colors.count > 1 {
            return AnyShapeStyle(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        return AnyShapeStyle(colors.first ?? .gray)
    }

    /// A bright badge color (Snapchat's yellow) takes a black logo.
    private var lightBadge: Bool {
        guard let hex = site.spec.colors.first else { return false }
        let r = Double((hex >> 16) & 0xFF), g = Double((hex >> 8) & 0xFF), b = Double(hex & 0xFF)
        return (0.299 * r + 0.587 * g + 0.114 * b) > 170
    }

    var body: some View {
        RoundedRectangle(cornerRadius: size / 4, style: .continuous)
            .fill(fill)
            .frame(width: size, height: size)
            .overlay(
                SiteLogo(site: site, size: size * 0.56)
                    .foregroundStyle(lightBadge ? Color.black : Color.white)
            )
    }
}

private struct Tip: View {
    let symbol: String
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(.tint)
                .frame(width: 22)
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
