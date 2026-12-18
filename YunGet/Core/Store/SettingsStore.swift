import Foundation
import SwiftUI

enum ThemeMode: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    private let defaults = UserDefaults.standard

    @Published var connections: Int {
        didSet { defaults.set(connections, forKey: Keys.connections) }
    }

    @Published var maxConcurrentTasks: Int {
        didSet { defaults.set(maxConcurrentTasks, forKey: Keys.maxConcurrentTasks) }
    }

    @Published var themeMode: ThemeMode {
        didSet { defaults.set(themeMode.rawValue, forKey: Keys.themeMode) }
    }

    @Published var clipboardWatch: Bool {
        didSet { defaults.set(clipboardWatch, forKey: Keys.clipboardWatch) }
    }

    @Published var showDescriptions: Bool {
        didSet { defaults.set(showDescriptions, forKey: Keys.showDescriptions) }
    }

    @Published var autoResolveOnPaste: Bool {
        didSet { defaults.set(autoResolveOnPaste, forKey: Keys.autoResolveOnPaste) }
    }

    private enum Keys {
        static let connections = "settings.connections"
        static let maxConcurrentTasks = "settings.maxConcurrentTasks"
        static let themeMode = "settings.themeMode"
        static let clipboardWatch = "settings.clipboardWatch"
        static let showDescriptions = "settings.showDescriptions"
        static let autoResolveOnPaste = "settings.autoResolveOnPaste"
    }

    private init() {
        let storedConnections = defaults.object(forKey: Keys.connections) as? Int
        connections = min(64, max(1, storedConnections ?? 16))
        let storedConcurrent = defaults.object(forKey: Keys.maxConcurrentTasks) as? Int
        maxConcurrentTasks = min(8, max(1, storedConcurrent ?? 3))
        themeMode = ThemeMode(rawValue: defaults.string(forKey: Keys.themeMode) ?? "") ?? .system
        clipboardWatch = defaults.object(forKey: Keys.clipboardWatch) as? Bool ?? false
        showDescriptions = defaults.object(forKey: Keys.showDescriptions) as? Bool ?? true
        autoResolveOnPaste = defaults.object(forKey: Keys.autoResolveOnPaste) as? Bool ?? false
    }
}
