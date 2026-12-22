import SwiftUI

// MARK: - 全局品牌主题（Cloudflare 橙）
enum CFTheme {
    static let orange = Color(red: 0.957, green: 0.510, blue: 0.129)      // #F48221
    static let orangeDeep = Color(red: 0.898, green: 0.400, blue: 0.090)  // #E56617
    static let orangeLight = Color(red: 1.000, green: 0.725, blue: 0.322) // #FFB952

    static let brand = LinearGradient(
        colors: [orangeLight, orange, orangeDeep],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let brandSoft = LinearGradient(
        colors: [orange.opacity(0.18), orange.opacity(0.02)],
        startPoint: .top,
        endPoint: .bottom
    )

    static let cardBG = Color(uiColor: .secondarySystemGroupedBackground)
    static let separator = Color(uiColor: .separator).opacity(0.35)

    static func typeColor(_ type: String) -> Color {
        switch type.uppercased() {
        case "A":     return Color(red: 0.20, green: 0.52, blue: 0.96)
        case "AAAA":  return .purple
        case "CNAME": return Color(red: 0.05, green: 0.60, blue: 0.60)
        case "MX":    return orange
        case "TXT":   return .gray
        case "NS":    return .indigo
        case "SRV":   return .pink
        case "CAA":   return Color(red: 0.85, green: 0.30, blue: 0.30)
        default:      return .secondary
        }
    }
}

// MARK: - 全局应用设置（深色模式）
@MainActor
final class AppSettings: ObservableObject {
    /// 0 = 跟随系统，1 = 浅色，2 = 深色
    @Published var themeMode: Int

    private let themeKey = "cf_theme_mode"

    init() {
        themeMode = UserDefaults.standard.integer(forKey: themeKey)
    }

    var colorScheme: ColorScheme? {
        switch themeMode {
        case 1: return .light
        case 2: return .dark
        default: return nil
        }
    }

    func setThemeMode(_ mode: Int) {
        themeMode = mode
        UserDefaults.standard.set(mode, forKey: themeKey)
    }
}

// MARK: - 品牌图标块
struct BrandBadge: View {
    let icon: String
    var side: CGFloat = 44
    var gradient: LinearGradient = CFTheme.brand

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: side * 0.46, weight: .semibold))
            .foregroundColor(.white)
            .frame(width: side, height: side)
            .background(gradient)
            .cornerRadius(side * 0.32)
            .shadow(color: CFTheme.orange.opacity(0.28), radius: 6, x: 0, y: 3)
    }
}

// MARK: - 状态/计数胶囊
struct StatusPill: View {
    let text: String
    let color: Color
    var systemImage: String? = nil

    var body: some View {
        HStack(spacing: 3) {
            if let systemImage = systemImage {
                Image(systemName: systemImage)
                    .font(.caption2)
            }
            Text(text)
                .font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(color.opacity(0.14))
        .foregroundColor(color)
        .cornerRadius(8)
    }
}

// MARK: - 空状态/错误态
struct StatePlaceholder: View {
    let icon: String
    let title: String
    let detail: String
    var tint: Color = .secondary
    var retry: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.10))
                    .frame(width: 68, height: 68)
                Image(systemName: icon)
                    .font(.system(size: 28, weight: .medium))
                    .foregroundColor(tint)
            }
            Text(title)
                .font(.subheadline.weight(.semibold))
            Text(detail)
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            if let retry = retry {
                Button(action: retry) {
                    Text("重试")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(CFTheme.orange)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }
}

// MARK: - Toast 修饰器
struct ToastModifier: ViewModifier {
    let message: String?

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let message = message, !message.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text(message)
                        .font(.footnote.weight(.medium))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(.regularMaterial, in: Capsule())
                .padding(.bottom, 26)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .animation(.easeInOut(duration: 0.22), value: message)
            }
        }
    }
}

extension View {
    func cfToast(_ message: String?) -> some View {
        modifier(ToastModifier(message: message))
    }
}
