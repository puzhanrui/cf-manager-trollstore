import SwiftUI

enum CleanupStepState: Equatable {
    case pending
    case running
    case succeeded
    case failed(String)
    case skipped(String)

    var label: String {
        switch self {
        case .pending: return "待执行"
        case .running: return "执行中"
        case .succeeded: return "已完成"
        case .failed: return "失败"
        case .skipped: return "已跳过"
        }
    }

    var color: Color {
        switch self {
        case .pending: return .secondary
        case .running: return .blue
        case .succeeded: return .green
        case .failed: return .red
        case .skipped: return .orange
        }
    }

    var isDone: Bool {
        switch self {
        case .succeeded, .skipped: return true
        default: return false
        }
    }
}

struct CleanupItem: Identifiable {
    enum Kind {
        case route(WorkerRouteScope)
        case domain(CFWorkerDomain)
        case cron
        case secret(String)
        case worker
        case kvNamespace(id: String, title: String)
        case r2Bucket(name: String)
        case d1Database(id: String)
        case queue(id: String, name: String)
        case bindingOnly(CFWorkerBinding)
    }

    let id: String
    let kind: Kind
    let title: String
    let detail: String
    let order: Int
    var selected: Bool
    var state: CleanupStepState = .pending
    let selectable: Bool
}

@MainActor
final class WorkerCleanupViewModel: ObservableObject {
    @Published var items: [CleanupItem] = []
    @Published var isLoading = false
    @Published var isRunning = false
    @Published var errorMessage: String?
    @Published var loadWarnings: [String] = []
    @Published var finished = false

    let api: CloudflareAPI
    let accountID: String
    let worker: CFWorkerScript
    let routeScopes: [WorkerRouteScope]
    private var crons: [String] = []

    init(api: CloudflareAPI, accountID: String, worker: CFWorkerScript, routeScopes: [WorkerRouteScope]) {
        self.api = api
        self.accountID = accountID
        self.worker = worker
        self.routeScopes = routeScopes
    }

    var selectedItems: [CleanupItem] {
        items.filter { $0.selected && $0.selectable }
            .sorted { $0.order < $1.order }
    }

    var workerSelected: Bool {
        selectedItems.contains {
            if case .worker = $0.kind { return true }
            return false
        }
    }

    var hasUnselectedEntrypoints: Bool {
        workerSelected && items.contains { item in
            !item.selected && (isRoute(item) || isDomain(item))
        }
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        loadWarnings = []
        finished = false
        defer { isLoading = false }

        var result: [CleanupItem] = []
        for scope in routeScopes {
            result.append(CleanupItem(
                id: "route-\(scope.route.id)",
                kind: .route(scope),
                title: "路由 \(scope.route.pattern)",
                detail: "所属域名 \(scope.zoneName)。先删路由，避免流量继续指向将被删除的 Worker。",
                order: 10,
                selected: true,
                selectable: true
            ))
        }

        do {
            let domains = try await api.fetchWorkerDomains(accountID: accountID, service: worker.id)
            for domain in domains {
                result.append(CleanupItem(
                    id: "domain-\(domain.uid)",
                    kind: .domain(domain),
                    title: "自定义域名 \(domain.hostname ?? domain.uid)",
                    detail: "解除后该主机名不再路由到此 Worker。",
                    order: 20,
                    selected: true,
                    selectable: true
                ))
            }
        } catch {
            loadWarnings.append("自定义域名读取失败：\(error.localizedDescription)")
        }

        do {
            let schedules = try await api.fetchWorkerSchedules(accountID: accountID, scriptName: worker.id)
            crons = schedules.compactMap { $0.cron }
            if !crons.isEmpty {
                result.append(CleanupItem(
                    id: "cron",
                    kind: .cron,
                    title: "Cron 定时触发（\(crons.count) 条）",
                    detail: crons.joined(separator: "，"),
                    order: 30,
                    selected: true,
                    selectable: true
                ))
            }
        } catch {
            loadWarnings.append("Cron 读取失败：\(error.localizedDescription)")
        }

        do {
            let secrets = try await api.fetchSecrets(accountID: accountID, scriptName: worker.id)
            for secret in secrets {
                result.append(CleanupItem(
                    id: "secret-\(secret.name)",
                    kind: .secret(secret.name),
                    title: "Secret \(secret.name)",
                    detail: "只显示名称，不显示值。删除 Worker 时会一并删除。",
                    order: 40,
                    selected: true,
                    selectable: true
                ))
            }
        } catch {
            loadWarnings.append("Secrets 读取失败：\(error.localizedDescription)")
        }

        var bindings: [CFWorkerBinding] = []
        do {
            let settings = try await api.fetchWorkerSettings(accountID: accountID, scriptName: worker.id)
            bindings = settings.bindings ?? []
        } catch {
            loadWarnings.append("Bindings 读取失败：\(error.localizedDescription)")
        }

        let kvTitles = await loadKVTitles()
        let sharedKV = await sharedKVNamespaceIDs(excluding: worker.id)
        let queuesByName = (try? await api.fetchQueuesByName(accountID: accountID)) ?? [:]

        result.append(CleanupItem(
            id: "worker",
            kind: .worker,
            title: "Worker 脚本 \(worker.id)",
            detail: "删除源码、版本入口和全部绑定。不可恢复，历史不保存源码。",
            order: 50,
            selected: true,
            selectable: true
        ))

        for binding in bindings {
            switch binding.type {
            case "kv_namespace":
                let namespaceID = binding.value(for: "namespace_id") ?? ""
                let title = kvTitles[namespaceID] ?? namespaceID
                let shared = sharedKV.contains(namespaceID)
                result.append(CleanupItem(
                    id: "kv-\(namespaceID)",
                    kind: .kvNamespace(id: namespaceID, title: title),
                    title: "KV 命名空间 \(title)",
                    detail: shared
                        ? "检测到其他 Worker 也在用，默认不删。勾选会连数据一起永久删除。"
                        : "绑定变量 \(binding.name)。默认不删；勾选会连数据一起永久删除。",
                    order: 60,
                    selected: false,
                    selectable: !namespaceID.isEmpty
                ))
            case "r2_bucket":
                let bucket = binding.value(for: "bucket_name") ?? ""
                result.append(CleanupItem(
                    id: "r2-\(bucket)",
                    kind: .r2Bucket(name: bucket),
                    title: "R2 存储桶 \(bucket)",
                    detail: "绑定变量 \(binding.name)。默认不删；非空桶会被 Cloudflare 拒绝删除。",
                    order: 61,
                    selected: false,
                    selectable: !bucket.isEmpty
                ))
            case "d1":
                let databaseID = binding.value(for: "database_id") ?? binding.value(for: "id") ?? ""
                result.append(CleanupItem(
                    id: "d1-\(databaseID)",
                    kind: .d1Database(id: databaseID),
                    title: "D1 数据库 \(databaseID)",
                    detail: "绑定变量 \(binding.name)。默认不删；勾选会永久删除数据库。",
                    order: 62,
                    selected: false,
                    selectable: !databaseID.isEmpty
                ))
            case "queue":
                let queueName = binding.value(for: "queue_name") ?? ""
                let queueID = queuesByName[queueName]?.queueID ?? ""
                result.append(CleanupItem(
                    id: "queue-\(queueName)",
                    kind: .queue(id: queueID, name: queueName),
                    title: "Queue 队列 \(queueName)",
                    detail: queueID.isEmpty
                        ? "未找到队列 ID，只能解除 Worker 后在 Queues 页面处理。"
                        : "绑定变量 \(binding.name)。默认不删；勾选会删除队列。",
                    order: 63,
                    selected: false,
                    selectable: !queueID.isEmpty
                ))
            case "secret_text":
                continue
            default:
                result.append(CleanupItem(
                    id: "binding-\(binding.id)",
                    kind: .bindingOnly(binding),
                    title: "绑定 \(binding.name)（\(binding.typeLabel)）",
                    detail: "\(binding.targetSummary)。删除 Worker 时一并解除，独立资源本身保留。",
                    order: 45,
                    selected: false,
                    selectable: false
                ))
            }
        }

        items = result.sorted { $0.order < $1.order }
        RemoteLog.shared.log(event: "worker_cleanup_loaded", count: items.count)
    }

    func run() async {
        guard !isRunning else { return }
        isRunning = true
        finished = false
        errorMessage = nil
        defer { isRunning = false }

        for item in selectedItems {
            guard let index = items.firstIndex(where: { $0.id == item.id }) else { continue }
            if items[index].state.isDone { continue }
            items[index].state = .running
            do {
                let skipReason = try await execute(items[index])
                if let skipReason = skipReason {
                    items[index].state = .skipped(skipReason)
                } else {
                    items[index].state = .succeeded
                }
                RemoteLog.shared.log(event: "worker_cleanup_step_succeeded", detail: stepName(items[index]))
            } catch {
                items[index].state = .failed(error.localizedDescription)
                errorMessage = "在「\(items[index].title)」停下：\(error.localizedDescription)\n已完成的步骤不会重复执行，处理后可继续重试。"
                RemoteLog.shared.log(
                    event: "worker_cleanup_step_failed",
                    level: "error",
                    detail: stepName(items[index])
                )
                recordHistory(result: "部分完成，在 \(items[index].title) 失败")
                return
            }
        }

        finished = true
        recordHistory(result: "已完成 \(selectedItems.count) 项")
        RemoteLog.shared.log(event: "worker_cleanup_completed", count: selectedItems.count)
    }

    private func execute(_ item: CleanupItem) async throws -> String? {
        switch item.kind {
        case .route(let scope):
            try await api.deleteRoute(zoneID: scope.zoneID, routeID: scope.route.id)
            return nil
        case .domain(let domain):
            guard let domainID = domain.id else {
                throw CFServiceError.cloudflare(["接口未返回自定义域名 ID"])
            }
            try await api.deleteWorkerDomain(accountID: accountID, domainID: domainID)
            return nil
        case .cron:
            try await api.updateWorkerSchedules(accountID: accountID, scriptName: worker.id, crons: [])
            return nil
        case .secret(let name):
            if workerSelected {
                return "随 Worker 一并删除"
            }
            try await api.deleteSecret(accountID: accountID, scriptName: worker.id, name: name)
            return nil
        case .worker:
            try await api.deleteWorker(accountID: accountID, scriptName: worker.id)
            return nil
        case .kvNamespace(let namespaceID, _):
            try await api.deleteKVNamespace(accountID: accountID, namespaceID: namespaceID)
            return nil
        case .r2Bucket(let bucketName):
            try await api.deleteR2Bucket(accountID: accountID, bucketName: bucketName)
            return nil
        case .d1Database(let databaseID):
            try await api.deleteD1Database(accountID: accountID, databaseID: databaseID)
            return nil
        case .queue(let queueID, _):
            try await api.deleteQueue(accountID: accountID, queueID: queueID)
            return nil
        case .bindingOnly:
            return "随 Worker 一并解除"
        }
    }

    private func loadKVTitles() async -> [String: String] {
        do {
            let namespaces = try await api.fetchKVNamespaces(accountID: accountID)
            var result: [String: String] = [:]
            for namespace in namespaces {
                result[namespace.id] = namespace.title
            }
            return result
        } catch {
            loadWarnings.append("KV 命名空间列表读取失败：\(error.localizedDescription)")
            return [:]
        }
    }

    private func sharedKVNamespaceIDs(excluding scriptName: String) async -> Set<String> {
        do {
            let workers = try await api.fetchWorkers(accountID: accountID)
            var shared: Set<String> = []
            for other in workers.prefix(50) where other.id != scriptName {
                if let settings = try? await api.fetchWorkerSettings(
                    accountID: accountID,
                    scriptName: other.id
                ) {
                    for binding in settings.bindings ?? [] where binding.type == "kv_namespace" {
                        if let namespaceID = binding.value(for: "namespace_id") {
                            shared.insert(namespaceID)
                        }
                    }
                }
            }
            return shared
        } catch {
            loadWarnings.append("共享资源检查失败，独立资源默认不删：\(error.localizedDescription)")
            return []
        }
    }

    private func recordHistory(result: String) {
        let titles = selectedItems.map { $0.title }.joined(separator: "；")
        api.recordHistory(
            kind: "worker_cleanup",
            title: "Worker 资源清理",
            detail: "Worker「\(worker.id)」清理向导：\(result)。勾选项：\(titles)。未勾选的 Zone、普通 DNS 和独立资源未动。",
            reversible: false
        )
    }

    private func isRoute(_ item: CleanupItem) -> Bool {
        if case .route = item.kind { return true }
        return false
    }

    private func isDomain(_ item: CleanupItem) -> Bool {
        if case .domain = item.kind { return true }
        return false
    }

    private func stepName(_ item: CleanupItem) -> String {
        switch item.kind {
        case .route: return "route"
        case .domain: return "domain"
        case .cron: return "cron"
        case .secret: return "secret"
        case .worker: return "worker"
        case .kvNamespace: return "kv"
        case .r2Bucket: return "r2"
        case .d1Database: return "d1"
        case .queue: return "queue"
        case .bindingOnly: return "binding"
        }
    }
}

struct WorkerCleanupView: View {
    @StateObject private var vm: WorkerCleanupViewModel
    @State private var showPreview = false
    let onWorkerDeleted: () -> Void

    init(
        api: CloudflareAPI,
        accountID: String,
        worker: CFWorkerScript,
        routeScopes: [WorkerRouteScope],
        onWorkerDeleted: @escaping () -> Void
    ) {
        _vm = StateObject(wrappedValue: WorkerCleanupViewModel(
            api: api,
            accountID: accountID,
            worker: worker,
            routeScopes: routeScopes
        ))
        self.onWorkerDeleted = onWorkerDeleted
    }

    var body: some View {
        List {
            Section(
                header: Text("清理范围"),
                footer: Text("默认只清路由、自定义域名、Cron、Secrets 和 Worker 本身；KV、R2、D1、Queue 等独立资源默认不删，必须手动勾选。Zone 和普通 DNS 记录永远不在此向导中删除。")
            ) {
                if vm.isLoading {
                    HStack { Spacer(); ProgressView("正在读取关联资源…"); Spacer() }
                }
                ForEach($vm.items) { $item in
                    HStack(alignment: .top, spacing: 10) {
                        Button {
                            if item.selectable && !vm.isRunning && !item.state.isDone {
                                item.selected.toggle()
                            }
                        } label: {
                            Image(systemName: item.selected ? "checkmark.square.fill" : "square")
                                .foregroundColor(item.selectable ? CFTheme.orange : .secondary)
                                .font(.title3)
                        }
                        .buttonStyle(.plain)
                        .disabled(!item.selectable || vm.isRunning)

                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(item.title)
                                    .font(.subheadline.weight(.medium))
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer()
                                StatusPill(text: item.state.label, color: item.state.color)
                            }
                            Text(item.detail)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            if case .failed(let message) = item.state {
                                Text(message).font(.caption).foregroundColor(.red)
                            }
                            if case .skipped(let message) = item.state {
                                Text(message).font(.caption).foregroundColor(.orange)
                            }
                        }
                    }
                    .padding(.vertical, 3)
                    .opacity(item.selectable || item.selected ? 1 : 0.65)
                }
            }

            if !vm.loadWarnings.isEmpty {
                Section(header: Text("读取提示")) {
                    ForEach(vm.loadWarnings, id: \.self) { warning in
                        Text(warning).font(.caption).foregroundColor(.orange)
                    }
                }
            }

            if vm.hasUnselectedEntrypoints {
                Section {
                    Text("你勾选了删除 Worker，但有路由或自定义域名未勾选。执行后这些入口会指向不存在的 Worker。")
                        .font(.caption).foregroundColor(.orange)
                }
            }

            if let error = vm.errorMessage {
                Section { Text(error).font(.caption).foregroundColor(.red) }
            }

            Section {
                Button(role: .destructive) {
                    showPreview = true
                } label: {
                    HStack {
                        Spacer()
                        Label(
                            vm.finished ? "清理已完成" : "预览并执行清理（\(vm.selectedItems.count) 项）",
                            systemImage: "trash"
                        )
                        Spacer()
                    }
                }
                .disabled(vm.isLoading || vm.isRunning || vm.selectedItems.isEmpty || vm.finished)
            }
        }
        .navigationTitle("资源清理向导")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .refreshable {
            if !vm.isRunning { await vm.load() }
        }
        .task { await vm.load() }
        .sheet(isPresented: $showPreview) {
            NavigationView {
                List {
                    Section(
                        header: Text("将按以下顺序执行"),
                        footer: Text("任一步失败会停在该步，已完成步骤不会重复。删除不可恢复。")
                    ) {
                        ForEach(vm.selectedItems) { item in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).font(.subheadline.weight(.medium))
                                Text(item.detail).font(.caption).foregroundColor(.secondary)
                            }
                        }
                    }
                    Section {
                        Button(role: .destructive) {
                            showPreview = false
                            Task {
                                await vm.run()
                                if vm.finished && vm.workerSelected {
                                    onWorkerDeleted()
                                }
                            }
                        } label: {
                            HStack {
                                Spacer()
                                Text("确认执行 \(vm.selectedItems.count) 项")
                                Spacer()
                            }
                        }
                    }
                }
                .navigationTitle("清理预览")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("取消") { showPreview = false }
                    }
                }
            }
        }
        .onAppear { RemoteLog.shared.log(event: "page_view", detail: "worker_cleanup") }
    }
}
