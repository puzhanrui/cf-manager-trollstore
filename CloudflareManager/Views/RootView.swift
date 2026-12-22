import SwiftUI

struct RootView: View {
    @StateObject private var store = AccountStore()
    @State private var showAccountManager = false

    private var activeAccount: CFAccount? {
        store.activeAccount
    }

    var body: some View {
        Group {
            if let account = activeAccount, let api = account.api {
                TabView {
                    ZoneListView(
                        api: api,
                        accountName: account.displayName,
                        showAccountManager: $showAccountManager
                    )
                    .tabItem {
                        Label("DNS", systemImage: "globe.americas.fill")
                    }

                    WorkersView(api: api, showAccountManager: $showAccountManager)
                        .tabItem {
                            Label("Workers", systemImage: "bolt.fill")
                        }

                    KVView(api: api, showAccountManager: $showAccountManager)
                        .tabItem {
                            Label("KV", systemImage: "tray.full.fill")
                        }

                    MoreView(api: api, showAccountManager: $showAccountManager)
                        .tabItem {
                            Label("更多", systemImage: "square.grid.2x2.fill")
                        }
                }
                .tint(CFTheme.orange)
                .id("\(account.id)-\(account.name)-\(account.mode)-\(account.token)-\(account.email)-\(account.globalKey)")
            } else {
                AccountSetupView(store: store)
            }
        }
        .sheet(isPresented: $showAccountManager) {
            AccountManagerView(store: store)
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
