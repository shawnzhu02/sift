import SwiftUI

/// Sift's own bottom bar: one button per app that is on, then Settings.
/// Tapping the current tab again takes its page back to the start. With more
/// tabs than fit, the bar scrolls sideways.
struct TabBar: View {
    @EnvironmentObject private var store: WebStore
    @EnvironmentObject private var features: FeatureStore

    /// Up to this many tabs share the width evenly; more than that scroll.
    static let fitting = 5
    static let scrollingWidth: CGFloat = 76

    var body: some View {
        let tabs = SiftTab.visible(features.features)
        Group {
            if tabs.count <= Self.fitting {
                HStack(spacing: 0) {
                    ForEach(tabs) { tab in button(tab).frame(maxWidth: .infinity) }
                }
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 0) {
                            ForEach(tabs) { tab in
                                button(tab).frame(width: Self.scrollingWidth).id(tab)
                            }
                        }
                    }
                    .onChange(of: store.tab) {
                        withAnimation { proxy.scrollTo(store.tab, anchor: .center) }
                    }
                }
            }
        }
        .background(.bar)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 0.5)
        }
    }

    private func button(_ tab: SiftTab) -> some View {
        Button {
            store.select(tab)
        } label: {
            VStack(spacing: 3) {
                Group {
                    if case .site(let site) = tab {
                        SiteLogo(site: site, size: 20)
                    } else {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 19, weight: .semibold))
                    }
                }
                .frame(height: 22)
                Text(tab.title)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 7)
            .padding(.bottom, 4)
            .foregroundStyle(store.tab == tab ? Color.accentColor : Color.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(store.tab == tab ? .isSelected : [])
    }
}

/// The strip above an app's page that picks between its pages (Instagram's
/// Messages, Feed, Search...). Shown only when the app has more than one.
struct PageSwitcher: View {
    @EnvironmentObject private var store: WebStore
    let site: SiteID
    let pages: [SitePage]

    var body: some View {
        let current = store.currentPage(site).id
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(pages) { page in
                        Button {
                            store.select(page: page.id, in: site)
                        } label: {
                            Text(page.title)
                                .font(.system(size: 13, weight: .semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .foregroundStyle(page.id == current ? Color.white : Color.primary)
                                .background(
                                    page.id == current ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.primary.opacity(0.08)),
                                    in: Capsule()
                                )
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .id(page.id)
                        .accessibilityAddTraits(page.id == current ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
            }
            .onChange(of: current) {
                withAnimation { proxy.scrollTo(current, anchor: .center) }
            }
        }
        .background(.bar)
    }
}

/// One app's tab: its page switcher, then its pages stacked with only the
/// current one showing. A page's web view is made the first time it is shown.
struct SitePageView: View {
    @EnvironmentObject private var store: WebStore
    @EnvironmentObject private var features: FeatureStore
    @EnvironmentObject private var clips: ClipAllowlist
    let site: SiteID

    var body: some View {
        let pages = features.features.pages(for: site)
        let current = store.role(for: site)
        VStack(spacing: 0) {
            if pages.count > 1 {
                PageSwitcher(site: site, pages: pages)
            }
            ZStack(alignment: .top) {
                Color(.systemBackground)
                ForEach(pages) { page in
                    let role = WebRole(site, page.id)
                    if store.opened.contains(role) {
                        WebPage(controller: store.controller(role))
                            .opacity(role == current ? 1 : 0)
                            .allowsHitTesting(role == current)
                    }
                }
                if let hint = emptyClipsHint(current) {
                    Text(hint)
                        .font(.footnote.weight(.medium))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .padding(.horizontal, 24)
                        .padding(.top, 6)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    /// Following-only Reels or Shorts with nothing collected yet.
    private func emptyClipsHint(_ role: WebRole) -> String? {
        guard role == .reels || role == .shorts,
              features.features.clips(site) == .following, clips.list(site).ids.isEmpty else { return nil }
        return role == .reels
            ? "No reels yet. Scroll this feed so Sift can find reels from people you follow, then tap Reels again."
            : "No Shorts yet. Scroll your subscriptions here so Sift can find their Shorts, then tap Shorts again."
    }
}
