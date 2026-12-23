import SwiftUI

@main
struct CloudflareManagerApp: App {
    @StateObject private var settings = AppSettings()
    @StateObject private var appLock = AppLockManager()

    init() {
        RemoteLog.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(appLock)
                .preferredColorScheme(settings.colorScheme)
        }
    }
}
