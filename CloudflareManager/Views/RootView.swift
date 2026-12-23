import SwiftUI

struct RootView: View {
    @StateObject private var store = AccountStore()
    @EnvironmentObject private var appLock: AppLockManager
    @Environment(\.scenePhase) private var scenePhase
    @State private var showAccountManager = false
    @State private var selectedTab = 0

    private var activeAccount: CFAccount? {
        store.activeAccount
    }

    var body: some View {
        Group {
            if let account = activeAccount, let api = account.api {
                TabView(selection: $selectedTab) {
                    ZoneListView(
                        api: api,
                        accountName: account.displayName,
                        showAccountManager: $showAccountManager
                    )
                    .tabItem {
                        Label("DNS", systemImage: "globe.americas.fill")
                    }
                    .tag(0)

                    WorkersView(api: api, showAccountManager: $showAccountManager)
                        .tabItem {
                            Label("Workers", systemImage: "bolt.fill")
                        }
                        .tag(1)

                    KVView(api: api, showAccountManager: $showAccountManager)
                        .tabItem {
                            Label("KV", systemImage: "tray.full.fill")
                        }
                        .tag(2)

                    MoreView(
                        api: api,
                        accounts: store.accounts,
                        currentAccountID: account.id,
                        showAccountManager: $showAccountManager
                    )
                        .tabItem {
                            Label("更多", systemImage: "square.grid.2x2.fill")
                        }
                        .tag(3)
                }
                .tint(CFTheme.orange)
                .id("\(account.id)-\(store.credentialRevision)")
            } else {
                AccountSetupView(store: store)
            }
        }
        .sheet(isPresented: $showAccountManager) {
            AccountManagerView(store: store)
        }
        .overlay {
            if appLock.isEnabled && scenePhase != .active {
                PrivacyShieldView()
            } else if appLock.isLocked {
                AppLockView(lock: appLock)
            }
        }
        .onChange(of: scenePhase) { phase in
            appLock.handleScenePhase(phase)
            if phase == .active {
                Task { await RemoteLog.shared.flush() }
            }
        }
        .onChange(of: selectedTab) { tab in
            let names = ["dns", "workers", "kv", "more"]
            RemoteLog.shared.log(event: "page_view", detail: names.indices.contains(tab) ? names[tab] : "unknown")
        }
        .task {
            if appLock.isLocked {
                appLock.authenticate()
            }
        }
    }
}

// 首次启动、或删光账号时的引导页
private struct AccountSetupView: View {
    @ObservedObject var store: AccountStore
    @State private var draft = CFAccount(name: "默认账号", mode: 0)

    var body: some View {
        AuthView(account: $draft, hidesCancel: true) {
            store.add(draft)
        }
    }
}
