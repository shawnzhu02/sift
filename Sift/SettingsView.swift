import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: WebStore
    @EnvironmentObject private var accounts: AccountStatus
    @EnvironmentObject private var featureStore: FeatureStore
    @State private var confirmSignOut = false
    @State private var confirmReset = false
    /// The app whose switches are showing.
    @AppStorage("settings.site") private var pickedSite = SiteID.instagram.rawValue

    private var f: Binding<Features> { $featureStore.features }

    var body: some View {
        List {
            Section {
                VStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal.decrease.circle.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.tint)
                    Text("Sift").font(.title2.bold())
                    Text("Pick exactly what each app is allowed to show you.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
            }

            appsSection

            Section("Accounts") {
                ForEach(featureStore.features.enabledSites) { site in
                    HStack(spacing: 12) {
                        SiteBadge(site: site, size: 30)
                        Text(site.spec.name)
                        Spacer()
                        if accounts.isConnected(site) {
                            Label("Connected", systemImage: "checkmark.circle.fill")
                                .labelStyle(.titleAndIcon)
                                .font(.subheadline)
                                .foregroundStyle(.green)
                        } else {
                            Button("Connect") { store.connect(site) }
                                .buttonStyle(.borderedProminent)
                                .buttonBorderShape(.capsule)
                        }
                    }
                }
            }

            if let site = shownSite {
                Section {
                    Picker(selection: Binding(get: { site }, set: { pickedSite = $0.rawValue })) {
                        ForEach(featureStore.features.enabledSites) { Text($0.spec.name).tag($0) }
                    } label: {
                        HStack(spacing: 12) {
                            SiteBadge(site: site, size: 30)
                            Text("Switches for")
                        }
                    }
                    .pickerStyle(.menu)
                } header: {
                    Text("App switches")
                }
                switch site {
                case .instagram:
                    presetsSection
                    instagramSection
                case .youtube:
                    youtubeSection
                default:
                    siteSection(site)
                }
            }

            Section {
                DisclosureGroup {
                    ForEach(featureStore.features.enabledSites) { site in
                        summaryRow(site.spec.name, featureStore.features.blockedSummary(for: site))
                    }
                } label: {
                    Label("What Sift blocks right now", systemImage: "hand.raised")
                }
                Button {
                    confirmReset = true
                } label: {
                    Label("Back to strict", systemImage: "arrow.counterclockwise")
                }
                .disabled(featureStore.features.isStrict)
            } footer: {
                Text("Strict is DMs and Subscriptions only: no feeds, no Reels or Shorts. The apps you turned on stay on.")
            }

            Section("Native apps") {
                #if SHIELD
                ShieldSection()
                #else
                Label {
                    Text("Delete the apps themselves, or give them a 1 minute Screen Time limit with a passcode someone else knows. Sift will block them itself once Apple approves Screen Time access.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: "hourglass")
                }
                #endif
            }

            Section {
                Button(role: .destructive) { confirmSignOut = true } label: {
                    Label("Sign out of everything", systemImage: "rectangle.portrait.and.arrow.right")
                }
            } footer: {
                // Redrawn when new filters arrive (store.filtersUpdated is published).
                VStack(spacing: 2) {
                    Text(versionText)
                    Text(FilterUpdates.statusText)
                }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
            }
        }
        .listStyle(.insetGrouped)
        .confirmationDialog(
            "Sign out of every app?",
            isPresented: $confirmSignOut,
            titleVisibility: .visible
        ) {
            Button("Sign out", role: .destructive) { store.signOutEverywhere() }
        }
        .confirmationDialog(
            "Turn every switch back to strict?",
            isPresented: $confirmReset,
            titleVisibility: .visible
        ) {
            Button("Back to strict", role: .destructive) { featureStore.reset() }
        }
    }

    /// The app picked in the menu, or the first app that is on.
    private var shownSite: SiteID? {
        let on = featureStore.features.enabledSites
        return on.first { $0.rawValue == pickedSite } ?? on.first
    }

    // MARK: - Apps

    private var appsSection: some View {
        Section {
            ForEach(featureStore.features.orderedSites) { site in
                Toggle(isOn: Binding(
                    get: { featureStore.features.isEnabled(site) },
                    set: { featureStore.features.setEnabled(site, $0) }
                )) {
                    HStack(spacing: 12) {
                        SiteBadge(site: site, size: 30)
                        Text(site.spec.name)
                        if site.spec.beta {
                            Text("Beta")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .foregroundStyle(.secondary)
                                .background(Color.primary.opacity(0.08), in: Capsule())
                        }
                    }
                }
            }
            .onMove { featureStore.features.moveSites(from: $0, to: $1) }
        } header: {
            Text("Apps")
        } footer: {
            Text("Each app that is on gets a tab, in this order. Hold a row and drag to reorder. Beta apps are new: their filters may miss things, and get fixed without an app update.")
        }
    }

    // MARK: - Apps drawn from their table

    private func siteSection(_ site: SiteID) -> some View {
        let spec = site.spec
        return Section {
            ForEach(spec.features + [SiteSpec.nav], id: \.id) { feature in
                SwitchRow(feature.title, feature.symbol, feature.detail, Binding(
                    get: { featureStore.features.isOn(feature.id, site) },
                    set: { featureStore.features.set(feature.id, site, $0) }
                ))
            }
            shortcut("\(spec.name) settings", "gearshape", spec.account, site)
        } footer: {
            Text(spec.note)
        }
    }

    // MARK: - Quick setups

    private var presetsSection: some View {
        Section {
            Button {
                featureStore.features = featureStore.features.applyingInstagram(from: .everythingButReels)
            } label: {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Instagram: everything but Reels")
                        Text("Following feed that ends, posting, stories, profiles, search and notifications. No Reels, no Explore.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "sparkles")
                }
            }
            .foregroundStyle(.primary)
        } header: {
            Text("Quick setups")
        } footer: {
            Text("Changes only the Instagram switches. Back to strict resets everything.")
        }
    }

    // MARK: - Instagram

    private var instagramSection: some View {
        Section {
            ClipModeRow(
                title: "Reels",
                symbol: "play.square.stack",
                mode: f.igReels,
                detail: clipDetail(featureStore.features.igReels, who: "people you follow")
            )
            SwitchRow("Feed", "square.grid.2x2", "Home, showing only people you follow. Adds a Feed page.", f.igFeed)
            if featureStore.features.igFeed {
                SwitchRow("Stop when caught up", "checkmark.circle", "The feed ends at posts you have already seen, or older than 3 days.", f.igFeedCaughtUp)
                Picker(selection: f.igFeedMax) {
                    ForEach([10, 20, 30, 50, 100], id: \.self) { Text("\($0) posts").tag($0) }
                    Text("No limit").tag(0)
                } label: {
                    Label("Posts per visit", systemImage: "number")
                }
            }
            SwitchRow("Posting", "plus.app", "Make posts. The Feed tab keeps Instagram's own Create button.", f.igPosting)
            SwitchRow("Profiles", "person.crop.circle", "Open people's profile pages.", f.igProfiles)
            SwitchRow("Stories", "circle.dashed", "One person's stories at a time, never on to someone else's.", f.igStories)
            SwitchRow("Search", "magnifyingglass", "Search for people. Adds a Search page.", f.igSearch)
            SwitchRow("Notifications", "heart", "Likes, follows and comments on your posts. Adds an Activity page.", f.igNotifications)
            SwitchRow("Explore", "safari", "The recommended Explore grid. Adds an Explore page.", f.igExplore)
            SwitchRow("Suggested posts", "sparkles", "\"Suggested for you\" and \"More posts from\" blocks.", f.igSuggested)
            SwitchRow("Comments", "text.bubble", "Comments under a post.", f.igComments)
            SwitchRow("Saved", "bookmark", "Your saved posts.", f.igSaved)
            SwitchRow(SiteSpec.nav.title, SiteSpec.nav.symbol, SiteSpec.nav.detail, f.igNav)
            shortcut("Instagram settings", "gearshape", "https://www.instagram.com/accounts/edit/", .instagram)
        } footer: {
            Text("Your DMs and your own profile are always on.")
        }
    }

    // MARK: - YouTube

    private var youtubeSection: some View {
        Section {
            ClipModeRow(
                title: "Shorts",
                symbol: "play.square.stack",
                mode: f.ytShorts,
                detail: clipDetail(featureStore.features.ytShorts, who: "channels you subscribe to")
            )
            SwitchRow("Search", "magnifyingglass", "Search for videos and channels.", f.ytSearch)
            SwitchRow("Comments", "text.bubble", "Comments under videos.", f.ytComments)
            SwitchRow("Library", "books.vertical", "Your history, playlists and Watch later. Adds a Library page.", f.ytLibrary)
            SwitchRow("Up next", "list.bullet.below.rectangle", "Related videos under a video and the end screen.", f.ytUpNext)
            SwitchRow("Autoplay", "play.circle", "Start the next video when one ends.", f.ytAutoplay)
            SwitchRow("Home", "house", "YouTube's recommended Home feed and trending. Adds a Home page.", f.ytHome)
            SwitchRow(SiteSpec.nav.title, SiteSpec.nav.symbol, SiteSpec.nav.detail, f.ytNav)
            if featureStore.features.ytLibrary {
                shortcut("History", "clock.arrow.circlepath", "https://m.youtube.com/feed/history", .youtube)
            }
            shortcut("Google account", "person.crop.circle", "https://myaccount.google.com/", .youtube)
        } footer: {
            Text("Your Subscriptions are always on.")
        }
    }

    private func clipDetail(_ mode: ClipMode, who: String) -> String {
        switch mode {
        case .off: return "Only ones sent to you in a DM or a link, one at a time."
        case .following: return "Only from \(who). Swiping stops after the last one. Adds a page for them."
        case .all: return "Everything, including recommendations. Adds a page for them."
        }
    }

    private func shortcut(_ title: String, _ symbol: String, _ url: String, _ site: SiteID) -> some View {
        Button {
            store.open(URL(string: url)!, in: site)
        } label: {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .foregroundStyle(.primary)
    }

    private func summaryRow(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(text).font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "Sift \(version) (\(build))"
    }
}

/// One on/off switch with a plain one-line description under its name.
struct SwitchRow: View {
    let title: String
    let symbol: String
    let detail: String
    @Binding var isOn: Bool

    init(_ title: String, _ symbol: String, _ detail: String, _ isOn: Binding<Bool>) {
        self.title = title
        self.symbol = symbol
        self.detail = detail
        self._isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: symbol)
            }
        }
    }
}

/// Off / Following / All for Reels or Shorts.
struct ClipModeRow: View {
    let title: String
    let symbol: String
    @Binding var mode: ClipMode
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
            Picker(title, selection: $mode) {
                ForEach(ClipMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Text(detail)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}
