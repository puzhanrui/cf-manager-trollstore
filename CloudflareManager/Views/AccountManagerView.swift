import SwiftUI

struct AccountManagerView: View {
    @ObservedObject var store: AccountStore
    @Environment(\.dismiss) private var dismiss

    @State private var showAdd = false
    @State private var editing: CFAccount?
    @State private var deleting: CFAccount?

    var body: some View {
        NavigationView {
            List {
                if let warning = store.storageWarning {
                    Section {
                        Label(warning, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundColor(.orange)
                    }
                }
                if store.accounts.isEmpty {
                    Section {
                        VStack(spacing: 10) {
                            Image(systemName: "person.crop.circle.badge.plus")
                                .font(.system(size: 36))
                                .foregroundColor(.secondary)
                            Text("还没有账号")
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                    }
                }

                Section(header: Text("已保存账号")) {
                    ForEach(store.accounts) { account in
                        let isActive = account.id == store.activeID
                        HStack(spacing: 12) {
                            BrandBadge(
                                icon: "person.fill",
                                side: 40,
                                gradient: isActive
                                    ? CFTheme.brand
                                    : LinearGradient(colors: [.gray.opacity(0.55), .gray.opacity(0.3)], startPoint: .topLeading, endPoint: .bottomTrailing)
                            )
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(account.displayName)
                                        .font(.subheadline.weight(.semibold))
                                    if isActive {
                                        StatusPill(text: "当前", color: CFTheme.orange)
                                    }
                                }
                                Text(account.credentialSummary)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.secondary.opacity(0.5))
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            store.select(account)
                            dismiss()
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button {
                                editing = account
                            } label: {
                                Label("编辑", systemImage: "pencil")
                            }
                            .tint(.blue)
                            Button(role: .destructive) {
                                deleting = account
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }

                Section(
                    header: Text("说明"),
                    footer: Text("点击账号即可切换；左滑可编辑或删除。Token 与 Global Key 保存在 iOS 钥匙串，账号名称等元数据保存在本机。")
                ) {
                    Button {
                        showAdd = true
                    } label: {
                        Label("添加账号", systemImage: "plus.circle.fill")
                    }
                }
            }
            .navigationTitle("账号管理")
            .navigationBarTitleDisplayMode(.inline)
            .tint(CFTheme.orange)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack {
                        Button("完成") { dismiss() }
                    }
                }
            }
            .alert("删除本机账号", isPresented: Binding(
                get: { deleting != nil },
                set: { if !$0 { deleting = nil } }
            )) {
                Button("取消", role: .cancel) { deleting = nil }
                Button("删除", role: .destructive) {
                    if let account = deleting {
                        deleting = nil
                        store.delete(account)
                    }
                }
            } message: {
                Text("只删除这台手机上保存的账号和钥匙串凭证，不会删除 Cloudflare 账号本身。确定删除吗？")
            }
            .sheet(isPresented: $showAdd) {
                AccountAddSheet(store: store)
            }
            .sheet(item: $editing) { account in
                AccountEditSheet(account: account, store: store)
            }
        }
    }
}

private struct AccountAddSheet: View {
    @ObservedObject var store: AccountStore
    @State private var draft = CFAccount(name: "", mode: 0)

    var body: some View {
        AuthView(account: $draft, isNew: true) {
            store.add(draft)
        }
    }
}

private struct AccountEditSheet: View {
    @ObservedObject var store: AccountStore
    @State private var draft: CFAccount

    init(account: CFAccount, store: AccountStore) {
        self.store = store
        _draft = State(initialValue: account)
    }

    var body: some View {
        AuthView(account: $draft) {
            store.update(draft)
        }
    }
}
