import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

/// Material 3 配色，取自 YunGet 安卓端 `ui/theme/Color.kt`。
struct ThemeColors {
    let scheme: ColorScheme
    var isDark: Bool { scheme == .dark }

    var primary: Color { isDark ? Color(hex: 0x0A84FF) : Color(hex: 0x0069E0) }
    var onPrimary: Color { isDark ? Color(hex: 0x00152B) : Color(hex: 0xFFFFFF) }
    var primaryContainer: Color { isDark ? Color(hex: 0x003B66) : Color(hex: 0xD9ECFF) }
    var onPrimaryContainer: Color { isDark ? Color(hex: 0xCFE5FF) : Color(hex: 0x004A99) }

    var secondary: Color { isDark ? Color(hex: 0xC3CBD8) : Color(hex: 0x596577) }
    var secondaryContainer: Color { isDark ? Color(hex: 0x303844) : Color(hex: 0xE4ECF6) }
    var onSecondaryContainer: Color { isDark ? Color(hex: 0xDDE4EF) : Color(hex: 0x273545) }

    var tertiary: Color { isDark ? Color(hex: 0x6DDBCB) : Color(hex: 0x007A6E) }
    var error: Color { isDark ? Color(hex: 0xFFB4AB) : Color(hex: 0xBA1A1A) }
    var errorContainer: Color { isDark ? Color(hex: 0x93000A) : Color(hex: 0xFFDAD6) }
    var onErrorContainer: Color { isDark ? Color(hex: 0xFFDAD6) : Color(hex: 0x93000A) }

    var background: Color { isDark ? Color(hex: 0x000000) : Color(hex: 0xF2F2F7) }
    var surface: Color { background }
    var onSurface: Color { isDark ? Color(hex: 0xF5F5F7) : Color(hex: 0x111114) }
    var onSurfaceVariant: Color { isDark ? Color(hex: 0xA1A1A6) : Color(hex: 0x62626A) }
    var surfaceVariant: Color { isDark ? Color(hex: 0x2C2C2E) : Color(hex: 0xE5E5EA) }

    var surfaceContainerLowest: Color { isDark ? Color(hex: 0x000000) : Color(hex: 0xFFFFFF) }
    var surfaceContainerLow: Color { isDark ? Color(hex: 0x111113) : Color(hex: 0xFFFFFF) }
    var surfaceContainer: Color { isDark ? Color(hex: 0x1C1C1E) : Color(hex: 0xF7F7FA) }
    var surfaceContainerHigh: Color { isDark ? Color(hex: 0x242426) : Color(hex: 0xECECF1) }
    var surfaceContainerHighest: Color { isDark ? Color(hex: 0x313134) : Color(hex: 0xE2E2E8) }

    var outline: Color { isDark ? Color(hex: 0x636366) : Color(hex: 0x8E8E93) }
    var outlineVariant: Color { isDark ? Color(hex: 0x38383A) : Color(hex: 0xD8D8DE) }

    var inverseSurface: Color { isDark ? Color(hex: 0xF5F5F7) : Color(hex: 0x1C1C1E) }
    var inverseOnSurface: Color { isDark ? Color(hex: 0x1C1C1E) : Color(hex: 0xF5F5F7) }
}

extension View {
    /// 统一的大标题样式（对应安卓端 34sp 粗体标题）。
    func pageTitleStyle(_ colors: ThemeColors) -> some View {
        self.font(.system(size: 32, weight: .bold))
            .foregroundStyle(colors.onSurface)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 卡片容器：对应安卓端的圆角 24 填充卡片。
struct CardBackground: ViewModifier {
    let colors: ThemeColors
    var cornerRadius: CGFloat = 24

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(colors.surfaceContainer)
            )
    }
}

extension View {
    func cardStyle(_ colors: ThemeColors, cornerRadius: CGFloat = 24) -> some View {
        modifier(CardBackground(colors: colors, cornerRadius: cornerRadius))
    }
}

/// 主按钮：对应安卓端 56 高胶囊按钮。
struct PrimaryButtonStyle: ButtonStyle {
    let colors: ThemeColors
    var enabled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(enabled ? colors.onPrimary : colors.onSurfaceVariant.opacity(0.7))
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(
                Capsule().fill(enabled ? colors.primary : colors.surfaceContainerHigh)
            )
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

/// 轻量提示条。
struct ToastView: View {
    let text: String
    let colors: ThemeColors

    var body: some View {
        Text(text)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(colors.inverseOnSurface)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(Capsule().fill(colors.inverseSurface.opacity(0.95)))
            .shadow(color: .black.opacity(0.18), radius: 12, x: 0, y: 6)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
