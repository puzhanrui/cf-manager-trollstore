import SwiftUI

// MARK: - Bindings

@MainActor
final class WorkerBindingsViewModel: ObservableObject {
    @Published var bindings: [CFWorkerBinding] = []
    @Published var kvNamespaces: [CFKVNamespace] = []
    @Published var r2Buckets: [CFR2Bucket] = []
    @Published var queues: [CFQueue] = []
    @Published var workers: [CFWorkerScript] = []
    @Published var isLoading = false
    @Published var isSaving = false
    @Published var errorMessage: String?
    @Published var toast: String?

    let api: CloudflareAPI
    let accountID: String
    let scriptName: String

    init(api: CloudflareAPI, accountID: String, scriptName: String) {
        self.api = api
        self.accountID = accountID
        self.scriptName = scriptName
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let settings = try await api.fetchWorkerSettings(accountID: accountID, scriptName: scriptName)
            bindings = settings.bindings ?? []
        } catch {
            errorMessage = error.localizedDescription
        }
        kvNamespaces = (try? await api.fetchKVNamespaces(accountID: accountID)) ?? []
        r2Buckets = (try? await api.fetchR2Buckets(accountID: accountID)) ?? []
        queues = (try? await api.fetchQueues(accountID: accountID)) ?? []
        workers = (try? await api.fetchWorkers(accountID: accountID)) ?? []
    }

    func save(binding: CFWorkerBinding, secretValue: String?, replacingName: String?) async -> Bool {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            if binding.type == "secret_text" {
                guard let secretValue = secretValue, !secretValue.isEmpty else {
                    errorMessage = "Secret 值不能为空"
                    return false
                }
                try await api.putSecret(
                    accountID: accountID,
                    scriptName: scriptName,
                    draft: CFSecretDraft(name: binding.name, text: secretValue)
                )
                if let replacingName = replacingName, replacingName != binding.name {
                    try await api.deleteSecret(
                        accountID: accountID,
                        scriptName: scriptName,
                        name: replacingName
                    )
                }
            } else {
                var next = bindings.filter { $0.name != (replacingName ?? binding.name) }
                // Secret 绑定由 Secrets 接口管理，重新上传时保留名称即可。
                next.append(binding)
                let readback = try await api.updateWorkerBindings(
                    accountID: accountID,
                    scriptName: scriptName,
                    bindings: next
                )
                guard (readback.bindings ?? []).contains(where: { $0.name == binding.name }) else {
                    throw CFServiceError.cloudflare(["保存后回读未找到绑定「\(binding.name)」，请刷新确认"])
                }
            }
            api.recordHistory(
                kind: "worker_binding_save",
                title: "修改 Worker 绑定",
                detail: "Worker「\(scriptName)」绑定「\(binding.name)」（\(binding.typeLabel)）已保存。历史不记录绑定值。",
                reversible: false
            )
            RemoteLog.shared.log(event: "worker_binding_saved", detail: binding.type)
            await load()
            showToast("绑定已保存")
            return true
        } catch {
            errorMessage = error.localizedDescription
            RemoteLog.shared.log(event: "worker_binding_save_failed", level: "error", detail: binding.type)
            return false
        }
    }

    func delete(binding: CFWorkerBinding) async {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            if binding.type == "secret_text" {
                try await api.deleteSecret(
                    accountID: accountID,
                    scriptName: scriptName,
                    name: binding.name
                )
            } else {
                let next = bindings.filter { $0.name != binding.name }
                let readback = try await api.updateWorkerBindings(
                    accountID: accountID,
                    scriptName: scriptName,
                    bindings: next
                )
                guard !(readback.bindings ?? []).contains(where: { $0.name == binding.name }) else {
                    throw CFServiceError.cloudflare(["删除后回读仍存在绑定「\(binding.name)」，请刷新确认"])
                }
            }
            api.recordHistory(
                kind: "worker_binding_delete",
                title: "删除 Worker 绑定",
                detail: "Worker「\(scriptName)」绑定「\(binding.name)」（\(binding.typeLabel)）已删除。",
                reversible: false
            )
            RemoteLog.shared.log(event: "worker_binding_deleted", detail: binding.type)
            await load()
            showToast("绑定已删除")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func showToast(_ message: String) {
        toast = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if toast == message { toast = nil }
        }
    }
}

struct WorkerBindingsView: View {
    @StateObject private var vm: WorkerBindingsViewModel
    @State private var editing: CFWorkerBinding?
    @State private var showAdd = false
    @State private var deleting: CFWorkerBinding?

    init(api: CloudflareAPI, accountID: String, scriptName: String) {
        _vm = StateObject(wrappedValue: WorkerBindingsViewModel(
            api: api, accountID: accountID, scriptName: scriptName
        ))
    }

    var body: some View {
        List {
            if let error = vm.errorMessage {
                Section { Text(error).font(.caption).foregroundColor(.red) }
            }
            Section(
                header: Text("绑定（\(vm.bindings.count)）"),
                footer: Text("修改普通绑定会用当前源码重新部署一次，并保留兼容性日期、Secrets 和未修改绑定。带静态资源绑定的 Worker 会被阻止修改，避免丢资源。")
            ) {
                if vm.bindings.isEmpty && !vm.isLoading {
                    Text("暂无绑定").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.bindings) { binding in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(binding.name).font(.subheadline.weight(.semibold))
                            Spacer()
                            StatusPill(text: binding.typeLabel, color: CFTheme.orange)
                        }
                        Text(binding.targetSummary)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .textSelection(.enabled)
                        if !binding.isEditable {
                            Text("此类型手机端只读，避免改坏复杂配置")
                                .font(.caption2).foregroundColor(.orange)
                        }
                    }
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if binding.isEditable { editing = binding }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if binding.isEditable {
                            Button(role: .destructive) {
                                deleting = binding
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                            Button {
                                editing = binding
                            } label: {
                                Label("编辑", systemImage: "pencil")
                            }
                            .tint(.blue)
                        }
                    }
                }
            }
            if vm.isLoading || vm.isSaving {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .navigationTitle("Bindings 绑定")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .refreshable { await vm.load() }
        .task { await vm.load() }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { showAdd = true } label: { Image(systemName: "plus") }
                    .disabled(vm.isSaving)
            }
        }
        .sheet(isPresented: $showAdd) {
            WorkerBindingEditView(vm: vm, existing: nil)
        }
        .sheet(item: $editing) { binding in
            WorkerBindingEditView(vm: vm, existing: binding)
        }
        .alert(item: $deleting) { binding in
            Alert(
                title: Text("删除绑定？"),
                message: Text("将删除「\(binding.name)」（\(binding.typeLabel)）并重新部署 Worker。独立资源本身不会被删除。"),
                primaryButton: .destructive(Text("删除")) {
                    Task { await vm.delete(binding: binding) }
                },
                secondaryButton: .cancel(Text("取消"))
            )
        }
        .cfToast(vm.toast)
        .onAppear { RemoteLog.shared.log(event: "page_view", detail: "worker_bindings") }
    }
}

private struct WorkerBindingEditView: View {
    @ObservedObject var vm: WorkerBindingsViewModel
    let existing: CFWorkerBinding?
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var type = "plain_text"
    @State private var target = ""
    @State private var secondary = ""
    @State private var secretValue = ""

    private let types: [(String, String)] = [
        ("plain_text", "普通变量"),
        ("secret_text", "Secret"),
        ("kv_namespace", "KV 命名空间"),
        ("r2_bucket", "R2 存储桶"),
        ("d1", "D1 数据库"),
        ("service", "Service 绑定"),
        ("queue", "Queue 队列"),
        ("durable_object_namespace", "Durable Object"),
        ("analytics_engine", "Analytics Engine")
    ]

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("绑定")) {
                    TextField("变量名，如 MY_KV", text: $name)
                        .autocapitalization(.allCharacters)
                        .disableAutocorrection(true)
                    Picker("类型", selection: $type) {
                        ForEach(types, id: \.0) { item in
                            Text(item.1).tag(item.0)
                        }
                    }
                    .disabled(existing != nil)
                }

                Section(header: Text(targetTitle), footer: Text(targetFooter)) {
                    if type == "secret_text" {
                        SecureField(existing == nil ? "Secret 值" : "输入新值覆盖（不回显旧值）", text: $secretValue)
                    } else if type == "plain_text" {
                        TextField("变量值", text: $target)
                    } else {
                        optionPicker
                        TextField(targetPlaceholder, text: $target)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                    }
                    if type == "service" {
                        TextField("环境（可选，如 production）", text: $secondary)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                    }
                    if type == "durable_object_namespace" {
                        TextField("所属 Worker（可选，留空为本 Worker）", text: $secondary)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                    }
                }

                if let error = vm.errorMessage {
                    Section { Text(error).font(.caption).foregroundColor(.red) }
                }
            }
            .navigationTitle(existing == nil ? "新增绑定" : "编辑绑定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        Task {
                            if await save() { dismiss() }
                        }
                    }
                    .disabled(vm.isSaving || !isValid)
                }
            }
            .onAppear(perform: fill)
        }
    }

    @ViewBuilder
    private var optionPicker: some View {
        switch type {
        case "kv_namespace" where !vm.kvNamespaces.isEmpty:
            Picker("选择命名空间", selection: $target) {
                Text("手动输入").tag("")
                ForEach(vm.kvNamespaces) { namespace in
                    Text(namespace.title).tag(namespace.id)
                }
            }
        case "r2_bucket" where !vm.r2Buckets.isEmpty:
            Picker("选择存储桶", selection: $target) {
                Text("手动输入").tag("")
                ForEach(vm.r2Buckets, id: \.uid) { bucket in
                    Text(bucket.displayName).tag(bucket.displayName)
                }
            }
        case "queue" where !vm.queues.isEmpty:
            Picker("选择队列", selection: $target) {
                Text("手动输入").tag("")
                ForEach(vm.queues, id: \.uid) { queue in
                    Text(queue.displayName).tag(queue.displayName)
                }
            }
        case "service" where !vm.workers.isEmpty:
            Picker("选择 Worker", selection: $target) {
                Text("手动输入").tag("")
                ForEach(vm.workers) { worker in
                    Text(worker.id).tag(worker.id)
                }
            }
        default:
            EmptyView()
        }
    }

    private var targetTitle: String {
        switch type {
        case "plain_text": return "变量值"
        case "secret_text": return "Secret 值"
        case "kv_namespace": return "命名空间 ID"
        case "r2_bucket": return "存储桶名称"
        case "d1": return "数据库 ID"
        case "service": return "目标 Worker"
        case "queue": return "队列名称"
        case "durable_object_namespace": return "Durable Object 类名"
        case "analytics_engine": return "数据集名称"
        default: return "目标"
        }
    }

    private var targetPlaceholder: String { targetTitle }

    private var targetFooter: String {
        switch type {
        case "secret_text": return "只写入，不回显；保存后不能从 App 读回。"
        case "kv_namespace": return "可从列表选择，也可手动粘贴命名空间 ID。"
        case "d1": return "填写 D1 数据库 ID；D1 管理功能在第三批补齐。"
        default: return "保存会重新部署当前源码，保留其他绑定与 Secrets。"
        }
    }

    private var isValid: Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedName.range(of: "^[A-Za-z_][A-Za-z0-9_]*$", options: .regularExpression) != nil else {
            return false
        }
        if type == "secret_text" {
            return !secretValue.isEmpty
        }
        if type == "plain_text" {
            return true
        }
        return !target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func fill() {
        guard let existing = existing else { return }
        name = existing.name
        type = existing.type
        switch existing.type {
        case "plain_text": target = existing.text ?? ""
        case "kv_namespace": target = existing.value(for: "namespace_id") ?? ""
        case "r2_bucket": target = existing.value(for: "bucket_name") ?? ""
        case "d1": target = existing.value(for: "database_id") ?? existing.value(for: "id") ?? ""
        case "service":
            target = existing.value(for: "service") ?? ""
            secondary = existing.value(for: "environment") ?? ""
        case "queue": target = existing.value(for: "queue_name") ?? ""
        case "durable_object_namespace":
            target = existing.value(for: "class_name") ?? ""
            secondary = existing.value(for: "script_name") ?? ""
        case "analytics_engine": target = existing.value(for: "dataset") ?? ""
        default: target = ""
        }
    }

    private func save() async -> Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTarget = target.trimmingCharacters(in: .whitespacesAndNewlines)
        var binding = existing ?? CFWorkerBinding(name: trimmedName, type: type)
        binding.setValue(trimmedName, for: "name")
        binding.setValue(type, for: "type")
        switch type {
        case "plain_text": binding.setValue(target, for: "text")
        case "kv_namespace": binding.setValue(trimmedTarget, for: "namespace_id")
        case "r2_bucket": binding.setValue(trimmedTarget, for: "bucket_name")
        case "d1":
            binding.setValue(trimmedTarget, for: "database_id")
            binding.setValue(nil, for: "id")
        case "service":
            binding.setValue(trimmedTarget, for: "service")
            binding.setValue(secondary.trimmingCharacters(in: .whitespacesAndNewlines), for: "environment")
        case "queue": binding.setValue(trimmedTarget, for: "queue_name")
        case "durable_object_namespace":
            binding.setValue(trimmedTarget, for: "class_name")
            binding.setValue(secondary.trimmingCharacters(in: .whitespacesAndNewlines), for: "script_name")
        case "analytics_engine": binding.setValue(trimmedTarget, for: "dataset")
        default: break
        }
        return await vm.save(
            binding: binding,
            secretValue: type == "secret_text" ? secretValue : nil,
            replacingName: existing?.name
        )
    }
}

// MARK: - 自定义域名

@MainActor
final class WorkerDomainsViewModel: ObservableObject {
    @Published var domains: [CFWorkerDomain] = []
    @Published var zones: [CFZone] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var toast: String?

    let api: CloudflareAPI
    let accountID: String
    let scriptName: String

    init(api: CloudflareAPI, accountID: String, scriptName: String) {
        self.api = api
        self.accountID = accountID
        self.scriptName = scriptName
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            domains = try await api.fetchWorkerDomains(accountID: accountID, service: scriptName)
        } catch {
            errorMessage = error.localizedDescription
        }
        zones = (try? await api.fetchZones()) ?? []
    }

    func add(zone: CFZone, hostname: String) async -> Bool {
        let trimmed = hostname.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed == zone.name || trimmed.hasSuffix(".\(zone.name)") else {
            errorMessage = "主机名必须属于所选域名 \(zone.name)"
            return false
        }
        do {
            _ = try await api.attachWorkerDomain(
                accountID: accountID,
                draft: CFWorkerDomainDraft(
                    zoneID: zone.id,
                    zoneName: zone.name,
                    hostname: trimmed,
                    service: scriptName,
                    environment: "production"
                )
            )
            api.recordHistory(
                zoneID: zone.id,
                zoneName: zone.name,
                kind: "worker_domain_add",
                title: "添加 Worker 自定义域名",
                detail: "Worker「\(scriptName)」已绑定 \(trimmed)。",
                reversible: false
            )
            RemoteLog.shared.log(event: "worker_domain_added")
            await load()
            showToast("自定义域名已添加")
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func delete(domain: CFWorkerDomain) async {
        guard let domainID = domain.id else {
            errorMessage = "接口未返回域名 ID，无法删除"
            return
        }
        do {
            try await api.deleteWorkerDomain(accountID: accountID, domainID: domainID)
            api.recordHistory(
                kind: "worker_domain_delete",
                title: "删除 Worker 自定义域名",
                detail: "Worker「\(scriptName)」的自定义域名 \(domain.hostname ?? domainID) 已解除绑定。",
                reversible: false
            )
            RemoteLog.shared.log(event: "worker_domain_deleted")
            await load()
            showToast("自定义域名已解除")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func showToast(_ message: String) {
        toast = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if toast == message { toast = nil }
        }
    }
}

struct WorkerDomainsView: View {
    @StateObject private var vm: WorkerDomainsViewModel
    @State private var showAdd = false
    @State private var deleting: CFWorkerDomain?

    init(api: CloudflareAPI, accountID: String, scriptName: String) {
        _vm = StateObject(wrappedValue: WorkerDomainsViewModel(
            api: api, accountID: accountID, scriptName: scriptName
        ))
    }

    var body: some View {
        List {
            if let error = vm.errorMessage {
                Section { Text(error).font(.caption).foregroundColor(.red) }
            }
            Section(
                header: Text("自定义域名（\(vm.domains.count)）"),
                footer: Text("自定义域名会由 Cloudflare 自动创建 DNS 记录和证书。解除绑定后，该主机名不再路由到此 Worker。")
            ) {
                if vm.domains.isEmpty && !vm.isLoading {
                    Text("暂无自定义域名").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.domains) { domain in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(domain.hostname ?? "未知主机名")
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Spacer()
                            StatusPill(
                                text: domain.enabled == false ? "未启用" : "已启用",
                                color: domain.enabled == false ? .orange : .green
                            )
                        }
                        Text("\(domain.zoneName ?? "") · \(domain.environment ?? "production")")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    .padding(.vertical, 3)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            deleting = domain
                        } label: {
                            Label("解除", systemImage: "link.badge.minus")
                        }
                    }
                }
            }
            if vm.isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .navigationTitle("自定义域名")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .refreshable { await vm.load() }
        .task { await vm.load() }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { showAdd = true } label: { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $showAdd) {
            WorkerDomainAddView(vm: vm)
        }
        .alert(item: $deleting) { domain in
            Alert(
                title: Text("解除自定义域名？"),
                message: Text("\(domain.hostname ?? "") 将不再路由到此 Worker。"),
                primaryButton: .destructive(Text("解除")) {
                    Task { await vm.delete(domain: domain) }
                },
                secondaryButton: .cancel(Text("取消"))
            )
        }
        .cfToast(vm.toast)
        .onAppear { RemoteLog.shared.log(event: "page_view", detail: "worker_domains") }
    }
}

private struct WorkerDomainAddView: View {
    @ObservedObject var vm: WorkerDomainsViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var selectedZoneID = ""
    @State private var hostname = ""

    private var selectedZone: CFZone? {
        vm.zones.first { $0.id == selectedZoneID } ?? vm.zones.first
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("域名")) {
                    if vm.zones.isEmpty {
                        Text("没有可选择的域名，请确认 Zone:Read 权限")
                            .font(.caption).foregroundColor(.orange)
                    } else {
                        Picker("所属域名", selection: $selectedZoneID) {
                            ForEach(vm.zones) { zone in
                                Text(zone.name).tag(zone.id)
                            }
                        }
                    }
                    TextField("完整主机名，如 api.example.com", text: $hostname)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .keyboardType(.URL)
                }
                if let error = vm.errorMessage {
                    Section { Text(error).font(.caption).foregroundColor(.red) }
                }
            }
            .navigationTitle("添加自定义域名")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("添加") {
                        guard let zone = selectedZone else { return }
                        Task {
                            if await vm.add(zone: zone, hostname: hostname) {
                                dismiss()
                            }
                        }
                    }
                    .disabled(selectedZone == nil || hostname.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if selectedZoneID.isEmpty {
                    selectedZoneID = vm.zones.first?.id ?? ""
                }
            }
        }
    }
}
