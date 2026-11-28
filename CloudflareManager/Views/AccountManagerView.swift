import SwiftUI

struct AccountManagerView: View {
    @ObservedObject var store: AccountStore
    @Environment(\.dismiss) private var dismiss

    @State private var showAdd = false
    @State private var editing: CFAccount?

    var body: some View {
        NavigationView {
            List {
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
                        HStack(spacing: 12) {
                            Image(systemName: account.id == store.activeID ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(account.id == store.activeID ? .green : .secondary)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(account.displayName)
                                    .font(.headline)
                                Text(account.credentialSummary)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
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
                                store.delete(account)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }

                Section(
                    header: Text("说明"),
                    footer: Text("点击账号即可切换；左滑可编辑或删除。凭证只保存在本机。")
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
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack {
                        Button("完成") { dismiss() }
                    }
                }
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
