import SwiftUI

struct WorkersView: View {
    @StateObject private var vm: WorkersViewModel
    @Binding var showAccountManager: Bool

    @State private var search = ""
    @State private var detailWorker: CFWorkerScript?
    @State private var showRouteAdd = false
    @State private var showAccountPicker = false

    init(api: CloudflareAPI, showAccountManager: Binding<Bool>) {
        _vm = StateObject(wrappedValue: WorkersViewModel(api: api))
        _showAccountManager = showAccountManager
    }

    private var filtered: [CFWorkerScript] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return vm.workers }
        return vm.workers.filter { $0.id.localizedCaseInsensitiveContains(query) }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )
    }

    var body: some View {
        NavigationView {
            ZStack {
                List {
                    if let account = vm.selectedAccount, vm.accounts.count > 1 {
                        Section(header: Text("当前账户")) {
                            Button {
                                showAccountPicker = true
                            } label: {
                                HStack {
                                    Image(systemName: "building.2")
                                        .foregroundColor(.blue)
                                    Text(account.name)
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                    Spacer()
                                    Image(systemName: "chevron.down")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }

                    Section(header: Text("Workers 脚本（\(vm.workers.count)）")) {
                        if filtered.isEmpty && !vm.isLoading {
                            VStack(spacing: 10) {
                                Image(systemName: vm.errorMessage == nil ? "bolt" : "exclamationmark.triangle")
                                    .font(.system(size: 36))
                                    .foregroundColor(vm.errorMessage == nil ? .secondary : .orange)
                                Text(vm.errorMessage == nil ? "没有 Workers 脚本" : "加载失败")
                                    .foregroundColor(.secondary)
                                if let error = vm.errorMessage {
                                    Text(error)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .multilineTextAlignment(.center)
                                    Button("重试") { Task { await vm.load() } }
                                        .buttonStyle(.bordered)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 28)
                        }

                        ForEach(filtered) { worker in
                            NavigationLink(destination: WorkerDetailView(
                                worker: worker,
                                vm: vm,
                                routeScopes: vm.routes.filter { $0.route.script == worker.id }
                            )) {
                                HStack(spacing: 12) {
                                    Image(systemName: "bolt.fill")
                                        .foregroundColor(.orange)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(worker.displayName)
                                            .font(.headline)
                                        Text("更新 \(worker.modifiedSummary)")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    let count = vm.routeCount(for: worker)
                                    if count > 0 {
                                        Text("\(count) 路由")
                                            .font(.caption2)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 3)
                                            .background(Color.green.opacity(0.12))
                                            .foregroundColor(.green)
                                            .cornerRadius(5)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }

                    Section(header: Text("路由（\(vm.routes.count)）")) {
                        if vm.routes.isEmpty {
                            Text("暂无路由绑定")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        ForEach(vm.routes) { scope in
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.turn.down.right")
                                    .font(.caption)
                                    .foregroundColor(.blue)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(scope.route.pattern)
                                        .font(.subheadline)
                                        .lineLimit(1)
                                    Text("\(scope.zoneName) → \(scope.route.script ?? "无脚本")")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    Task { await vm.deleteRoute(scope) }
                                } label: {
                                    Label("停用", systemImage: "xmark.circle")
                                }
                            }
                        }
                    }
                }

                if vm.isLoading && vm.workers.isEmpty {
                    ProgressView()
                }
            }
            .navigationTitle("Workers")
            .searchable(text: $search, prompt: "搜索脚本")
            .refreshable { await vm.load() }
            .task { await vm.load() }
            .alert("加载失败", isPresented: errorBinding) {
                Button("重试") { Task { await vm.load() } }
                Button("取消", role: .cancel) {}
            } message: {
                Text(vm.errorMessage ?? "")
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { showAccountManager = true } label: {
                        Image(systemName: "person.crop.circle")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 16) {
                        Button { showRouteAdd = true } label: {
                            Image(systemName: "plus.circle")
                        }
                    }
                }
            }
            .sheet(isPresented: $showRouteAdd) {
                RouteAddView(vm: vm)
            }
            .sheet(isPresented: $showAccountPicker) {
                AccountPickerView(vm: vm)
            }
            .overlay(alignment: .bottom) {
                if let toast = vm.toast {
                    Text(toast)
                        .font(.footnote)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.black.opacity(0.78))
                        .foregroundColor(.white)
                        .cornerRadius(16)
                        .padding(.bottom, 24)
                        .transition(.opacity)
                }
            }
        }
    }
}

private struct AccountPickerView: View {
    @ObservedObject var vm: WorkersViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                ForEach(vm.accounts) { account in
                    HStack {
                        Image(systemName: account.id == vm.selectedAccountID ? "checkmark.circle.fill" : "circle")
                            .foregroundColor(account.id == vm.selectedAccountID ? .green : .secondary)
                        Text(account.name)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        Task {
                            await vm.switchAccount(account.id)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle("选择账户")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack { Button("完成") { dismiss() } }
                }
            }
        }
    }
}
