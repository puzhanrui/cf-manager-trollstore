import SwiftUI

struct WorkersView: View {
    @StateObject private var vm: WorkersViewModel
    @Binding var showAccountManager: Bool

    @State private var search = ""
    @State private var detailWorker: CFWorkerScript?
    @State private var showRouteAdd = false
    @State private var showCreate = false
    @State private var showAccountPicker = false
    @State private var createdWorkerID: String?
    @State private var disablingRoute: WorkerRouteScope?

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
                            if let error = vm.errorMessage {
                                StatePlaceholder(
                                    icon: "exclamationmark.triangle",
                                    title: "加载失败",
                                    detail: error,
                                    tint: .orange
                                ) {
                                    Task { await vm.load() }
                                }
                            } else {
                                StatePlaceholder(
                                    icon: "bolt",
                                    title: "没有 Workers 脚本",
                                    detail: "确认凭证已授予 Workers Scripts Read 权限",
                                    tint: CFTheme.orange
                                )
                            }
                        }

                        ForEach(filtered) { worker in
                            NavigationLink(destination: WorkerDetailView(
                                worker: worker,
                                vm: vm,
                                routeScopes: vm.routes.filter { $0.route.script == worker.id }
                            )) {
                                HStack(spacing: 12) {
                                    BrandBadge(icon: "bolt.fill", side: 40)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(worker.displayName)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(1)
                                        Text("更新 \(worker.modifiedSummary)")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    let count = vm.routeCount(for: worker)
                                    if count > 0 {
                                        StatusPill(text: "\(count) 路由", color: .green, systemImage: "arrow.turn.down.right")
                                    }
                                }
                                .padding(.vertical, 5)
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
                                    disablingRoute = scope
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

                if let created = vm.workers.first(where: { $0.id == createdWorkerID }) {
                    NavigationLink(
                        destination: WorkerDetailView(
                            worker: created,
                            vm: vm,
                            routeScopes: vm.routes.filter { $0.route.script == created.id }
                        ),
                        tag: created.id,
                        selection: $createdWorkerID
                    ) {
                        EmptyView()
                    }
                    .hidden()
                }
            }
            .navigationTitle("Workers")
            .tint(CFTheme.orange)
            .searchable(text: $search, prompt: "搜索脚本")
            .refreshable { await vm.load() }
            .task { await vm.load() }
            .alert("加载失败", isPresented: errorBinding) {
                Button("重试") { Task { await vm.load() } }
                Button("取消", role: .cancel) {}
            } message: {
                Text(vm.errorMessage ?? "")
            }
            .alert("停用 Worker 路由", isPresented: Binding(
                get: { disablingRoute != nil },
                set: { if !$0 { disablingRoute = nil } }
            )) {
                Button("取消", role: .cancel) { disablingRoute = nil }
                Button("停用", role: .destructive) {
                if let scope = disablingRoute {
                    disablingRoute = nil
                    Task { await vm.deleteRoute(scope) }
                }
                }
            } message: {
                Text("删除这条路由后，对应路径不再由这个 Worker 处理。确定停用吗？")
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { showAccountManager = true } label: {
                        Image(systemName: "person.crop.circle")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 16) {
                        Button { showCreate = true } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("新建 Worker")
                        Button { showRouteAdd = true } label: {
                            Image(systemName: "arrow.turn.down.right")
                        }
                        .accessibilityLabel("新增路由")
                    }
                }
            }
            .sheet(isPresented: $showRouteAdd) {
                RouteAddView(vm: vm)
            }
            .sheet(isPresented: $showCreate) {
                WorkerCreateView(vm: vm) { created in
                    createdWorkerID = created.id
                }
            }
            .sheet(isPresented: $showAccountPicker) {
                AccountPickerView(vm: vm)
            }
            .cfToast(vm.toast)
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
