import SwiftUI
import LocalAuthentication

@MainActor
final class AppLockManager: ObservableObject {
    @Published private(set) var isEnabled: Bool
    @Published private(set) var timeoutSeconds: Int
    @Published private(set) var isLocked: Bool
    @Published private(set) var isAuthenticating = false
    @Published var lastError: String?

    private let enabledKey = "cf_app_lock_enabled"
    private let timeoutKey = "cf_app_lock_timeout_seconds"
    private var backgroundedAt: Date?

    init() {
        let defaults = UserDefaults.standard
        let enabled = defaults.bool(forKey: enabledKey)
        isEnabled = enabled
        let savedTimeout = defaults.object(forKey: timeoutKey) as? Int
        timeoutSeconds = [0, 60, 300].contains(savedTimeout ?? 60) ? (savedTimeout ?? 60) : 60
        isLocked = enabled
    }

    func handleScenePhase(_ phase: ScenePhase) {
        guard isEnabled else { return }
        switch phase {
        case .background, .inactive:
            if isAuthenticating { return }
            if backgroundedAt == nil { backgroundedAt = Date() }
            if timeoutSeconds == 0 { isLocked = true }
        case .active:
            if let backgroundedAt = backgroundedAt,
               Date().timeIntervalSince(backgroundedAt) >= TimeInterval(timeoutSeconds) {
                isLocked = true
            }
            backgroundedAt = nil
            if isLocked { authenticate() }
        @unknown default:
            break
        }
    }

    func authenticate() {
        guard isEnabled, isLocked, !isAuthenticating else { return }
        Task { _ = await evaluate(reason: "解锁 CF Manager") }
    }

    func setEnabled(_ enabled: Bool) async -> Bool {
        if enabled == isEnabled { return true }
        let ok = await evaluate(reason: enabled ? "开启应用锁" : "关闭应用锁", force: true)
        guard ok else { return false }
        isEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: enabledKey)
        isLocked = false
        backgroundedAt = nil
        RemoteLog.shared.log(event: enabled ? "app_lock_enabled" : "app_lock_disabled")
        return true
    }

    func setTimeout(_ seconds: Int) {
        guard [0, 60, 300].contains(seconds) else { return }
        timeoutSeconds = seconds
        UserDefaults.standard.set(seconds, forKey: timeoutKey)
    }

    @discardableResult
    private func evaluate(reason: String, force: Bool = false) async -> Bool {
        if isAuthenticating { return false }
        isAuthenticating = true
        lastError = nil
        defer { isAuthenticating = false }

        let context = LAContext()
        context.localizedCancelTitle = "取消"
        context.localizedFallbackTitle = "输入密码"
        var policyError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &policyError) else {
            lastError = "此设备未设置 Face ID、Touch ID 或锁屏密码，无法使用应用锁。"
            if force { isLocked = false }
            return false
        }
        do {
            let ok = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            if ok {
                isLocked = false
                backgroundedAt = nil
            }
            return ok
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }
}

struct AppLockView: View {
    @ObservedObject var lock: AppLockManager

    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground).ignoresSafeArea()
            VStack(spacing: 18) {
                BrandBadge(icon: "lock.fill", side: 72)
                Text("CF Manager 已锁定")
                    .font(.title3.bold())
                Text("使用 Face ID、Touch ID 或设备密码解锁")
                    .font(.caption)
                    .foregroundColor(.secondary)
                if let error = lock.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                }
                Button {
                    lock.authenticate()
                } label: {
                    if lock.isAuthenticating {
                        ProgressView()
                    } else {
                        Label("解锁", systemImage: "faceid")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(CFTheme.orange)
                .disabled(lock.isAuthenticating)
            }
            .padding(24)
        }
    }
}

struct PrivacyShieldView: View {
    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground).ignoresSafeArea()
            VStack(spacing: 14) {
                BrandBadge(icon: "bolt.fill", side: 64)
                Text("CF Manager")
                    .font(.headline)
            }
        }
    }
}
