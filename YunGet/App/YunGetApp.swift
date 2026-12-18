import SwiftUI

@main
struct YunGetApp: App {
    @ObservedObject private var settings = SettingsStore.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(settings.themeMode.colorScheme)
                .onOpenURL { url in
                    DeepLinkBus.shared.pendingText = url.absoluteString
                }
        }
    }
}
