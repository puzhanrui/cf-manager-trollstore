import SwiftUI

struct WorkerDetailView: View {
    let worker: CFWorkerScript
    @ObservedObject var vm: WorkersViewModel
    let routeScopes: [WorkerRouteScope]

    @State private var source: String?
    @State private var sourceLoading = false
    @State private var sourceError: String?
    @State private var showDeleteConfirm = false
    @State private var showEditor = false
    @State private var showSecrets = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section(header: Text("脚本信息")) {
                InfoRow(title: "名称", value: worker.displayName)
                InfoRow(title: "修改时间", value: worker.modifiedSummary)
                InfoRow(title: "创建时间", value: (worker.createdOn ?? "").isEmpty ? "未知" : String(worker.createdOn!.prefix(10)))
                InfoRow(title: "兼容性日期", value: worker.compatibilityDate ?? "未知")
                InfoRow(title: "Handlers", value: worker.handlersSummary.isEmpty ? "—" : worker.handlersSummary)
                InfoRow(title: "模块模式", value: worker.hasModules == true ? "是" : "否")
            }

            Section(header: Text("绑定路由（\(routeScopes.count)）")) {
                if routeScopes.isEmpty {
                    Text("未绑定到任何域名路径")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                ForEach(routeScopes) { scope in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(scope.route.pattern)
                            .font(.subheadline)
                        Text(scope.zoneName)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            }

            Section(header: Text("配置")) {
                NavigationLink(destination: SecretsView(
                    api: vm.api,
                    accountID: vm.selectedAccountID ?? "",
                    scriptName: worker.id
                )) {
                    HStack(spacing: 10) {
                        Image(systemName: "key.fill")
                            .foregroundColor(CFTheme.orange)
                        Text("环境变量 / Secrets")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(.secondary.opacity(0.5))
                    }
                }
                NavigationLink(destination: WorkerCronView(
                    api: vm.api,
                    accountID: vm.selectedAccountID ?? "",
                    scriptName: worker.id
                )) {
                    HStack(spacing: 10) {
                        Image(systemName: "clock.fill")
                            .foregroundColor(CFTheme.orange)
                        Text("Cron 定时触发")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(.secondary.opacity(0.5))
                    }
                }
                configLink(icon: "link", title: "Bindings 绑定",
                           destination: WorkerBindingsView(api: vm.api, accountID: vm.selectedAccountID ?? "", scriptName: worker.id))
                configLink(icon: "globe", title: "自定义域名",
                           destination: WorkerDomainsView(api: vm.api, accountID: vm.selectedAccountID ?? "", scriptName: worker.id))
                configLink(icon: "clock.arrow.circlepath", title: "版本与部署 / 回滚",
                           destination: WorkerVersionsView(api: vm.api, accountID: vm.selectedAccountID ?? "", scriptName: worker.id))
                configLink(icon: "waveform.path.ecg", title: "日志与指标",
                           destination: WorkerLogsView(api: vm.api, accountID: vm.selectedAccountID ?? "", scriptName: worker.id))
                configLink(icon: "paperplane", title: "在线测试请求",
                           destination: WorkerTestView(scriptName: worker.id, suggestedURL: suggestedTestURL))
            }

            Section(header: Text("资源关系")) {
                NavigationLink(destination: WorkerCleanupView(
                    api: vm.api,
                    accountID: vm.selectedAccountID ?? "",
                    worker: worker,
                    routeScopes: routeScopes,
                    onWorkerDeleted: {
                        Task {
                            await vm.load()
                            dismiss()
                        }
                    }
                )) {
                    HStack(spacing: 10) {
                        Image(systemName: "trash.square")
                            .foregroundColor(.red)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("资源清理向导")
                            Text("查看路由、域名、Cron、Secrets 与独立资源，逐项勾选清理")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(.secondary.opacity(0.5))
                    }
                }
            }

            Section(header: Text("源码")) {
                if sourceLoading {
                    HStack {
                        Spacer()
                        ProgressView("加载源码…")
                        Spacer()
                    }
                } else if let source = source {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label("index.js", systemImage: "doc.text")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(CFTheme.orange)
                            Spacer()
                            Button {
                                UIPasteboard.general.string = source
                                vm.showToast("源码已复制")
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.caption)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("复制源码")
                        }
                        Text(source)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(Color(uiColor: .tertiarySystemBackground))
                            .cornerRadius(8)
                    }
                    .padding(.vertical, 4)

                    Button {
                        showEditor = true
                    } label: {
                        HStack {
                            Spacer()
                            Label("编辑源码", systemImage: "square.and.pencil")
                            Spacer()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(CFTheme.orange)
                } else if let error = sourceError {
                    VStack(spacing: 8) {
                        Text(error)
                            .font(.caption)
                            .foregroundColor(.red)
                        Button("重试") { Task { await loadSource() } }
                    }
                } else {
                    Button("加载源码") { Task { await loadSource() } }
                }
            }

            Section {
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    HStack {
                        Spacer()
                        Label("删除此脚本", systemImage: "trash")
                        Spacer()
                    }
                }
            } footer: {
                Text("删除前请先移除绑定路由，否则路由会指向不存在的脚本。")
            }
        }
        .navigationTitle(worker.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .task { await loadSource() }
        .sheet(isPresented: $showEditor) {
            SourceEditorView(
                worker: worker,
                initialSource: source ?? "",
                vm: vm,
                onSaved: { updated in
                    source = updated
                }
            )
        }
        .alert("确认删除", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                Task {
                    await vm.deleteWorker(worker)
                    dismiss()
                }
            }
        } message: {
            Text("将永久删除 Workers 脚本「\(worker.displayName)」，此操作不可撤销。")
        }
    }

    private var suggestedTestURL: String {
        guard let pattern = routeScopes.first?.route.pattern else { return "" }
        var host = pattern
        if host.hasSuffix("/*") { host = String(host.dropLast(2)) }
        if host.hasPrefix("*.") { host = String(host.dropFirst(2)) }
        if host.contains("*") { return "" }
        return "https://\(host)/"
    }

    private func configLink<Destination: View>(
        icon: String,
        title: String,
        destination: Destination
    ) -> some View {
        NavigationLink(destination: destination) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .foregroundColor(CFTheme.orange)
                Text(title)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(.secondary.opacity(0.5))
            }
        }
    }

    private func loadSource() async {
        guard let accountID = vm.selectedAccountID else { return }
        sourceLoading = true
        sourceError = nil
        defer { sourceLoading = false }
        do {
            source = try await vm.api.downloadWorkerSource(
                accountID: accountID,
                scriptName: worker.id
            )
        } catch {
            sourceError = error.localizedDescription
        }
    }
}

private struct InfoRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack(alignment: .top) {
            Text(title)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .multilineTextAlignment(.trailing)
                .lineLimit(3)
        }
        .font(.caption)
    }
}
