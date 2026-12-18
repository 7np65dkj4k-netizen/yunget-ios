import SwiftUI

enum MainTab: String, CaseIterable, Identifiable {
    case resolve, drives, downloads, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .resolve: return "解析"
        case .drives: return "网盘"
        case .downloads: return "下载"
        case .settings: return "设置"
        }
    }

    var symbol: String {
        switch self {
        case .resolve: return "link"
        case .drives: return "cloud"
        case .downloads: return "arrow.down.to.line"
        case .settings: return "gearshape"
        }
    }
}

struct RootView: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var downloads = DownloadManager.shared
    @State private var tab: MainTab = .resolve

    var body: some View {
        let c = ThemeColors(scheme: scheme)
        ZStack(alignment: .bottom) {
            c.background.ignoresSafeArea()

            ZStack {
                ResolveView()
                    .opacity(tab == .resolve ? 1 : 0)
                    .allowsHitTesting(tab == .resolve)
                    .accessibilityHidden(tab != .resolve)
                DrivesView()
                    .opacity(tab == .drives ? 1 : 0)
                    .allowsHitTesting(tab == .drives)
                    .accessibilityHidden(tab != .drives)
                DownloadsView()
                    .opacity(tab == .downloads ? 1 : 0)
                    .allowsHitTesting(tab == .downloads)
                    .accessibilityHidden(tab != .downloads)
                SettingsView()
                    .opacity(tab == .settings ? 1 : 0)
                    .allowsHitTesting(tab == .settings)
                    .accessibilityHidden(tab != .settings)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            BottomTabBar(selection: $tab, activeDownloads: downloads.activeCount)
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }
}

struct BottomTabBar: View {
    @Binding var selection: MainTab
    var activeDownloads: Int
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let c = ThemeColors(scheme: scheme)
        HStack(spacing: 0) {
            ForEach(MainTab.allCases) { item in
                Button {
                    selection = item
                } label: {
                    VStack(spacing: 3) {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 20, weight: selection == item ? .semibold : .regular))
                                .frame(width: 28, height: 24)
                            if item == .downloads && activeDownloads > 0 {
                                Circle()
                                    .fill(c.error)
                                    .frame(width: 7, height: 7)
                                    .offset(x: 3, y: -1)
                            }
                        }
                        Text(item.title)
                            .font(.system(size: 11, weight: selection == item ? .semibold : .medium))
                    }
                    .foregroundStyle(selection == item ? c.primary : c.onSurfaceVariant)
                    .frame(maxWidth: .infinity)
                    .frame(height: 58)
                    .background(
                        Capsule(style: .continuous)
                            .fill(selection == item ? c.primary.opacity(0.14) : Color.clear)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(selection == item ? .isSelected : [])
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 4)
        .background(
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Rectangle().fill(c.background.opacity(0.72))
            }
            .ignoresSafeArea(edges: .bottom)
        )
        .overlay(alignment: .top) {
            Rectangle()
                .fill(c.outlineVariant.opacity(0.6))
                .frame(height: 0.5)
        }
    }
}
