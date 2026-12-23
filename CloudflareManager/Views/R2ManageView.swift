import SwiftUI

@MainActor
final class R2BucketViewModel: ObservableObject {
    @Published var bucket: CFR2Bucket?
    @Published var managedDomain: CFR2ManagedDomain?
    @Published var customDomains: [CFR2CustomDomain] = []
    @Published var corsRules: [CFJSONValue] = []
    @Published var lifecycleRules: [CFJSONValue] = []
    @Published var notifications: CFR2EventNotificationsResult?
    @Published var accountUsage: CFR2Usage?
    @Published var sectionErrors: [String: String] = [:]
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var toast: String?

    let api: CloudflareAPI
    let accountID: String
    let bucketName: String

    init(api: CloudflareAPI, accountID: String, bucketName: String) {
        self.api = api
        self.accountID = accountID
        self.bucketName = bucketName
    }

    var publicBaseURL: String? {
        if let custom = customDomains.first(where: { $0.enabled == true }),
           let domain = custom.domain {
            return "https://\(domain)"
        }
        if let managed = managedDomain, managed.enabled == true,
           let domain = managed.domain {
            return "https://\(domain)"
        }
        return nil
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        sectionErrors = [:]
        do {
            bucket = try await api.fetchR2Bucket(
                accountID: accountID,
                bucketName: bucketName
            )
        } catch {
            sectionErrors["bucket"] = error.localizedDescription
        }
        do {
            managedDomain = try await api.fetchR2ManagedDomain(
                accountID: accountID,
                bucketName: bucketName
            )
        } catch {
            sectionErrors["managed"] = error.localizedDescription
        }
        do {
            customDomains = try await api.fetchR2CustomDomains(
                accountID: accountID,
                bucketName: bucketName
            )
        } catch {
            sectionErrors["custom"] = error.localizedDescription
        }
        do {
            corsRules = try await api.fetchR2CORS(
                accountID: accountID,
                bucketName: bucketName
            )
        } catch {
            sectionErrors["cors"] = error.localizedDescription
        }
        do {
            lifecycleRules = try await api.fetchR2Lifecycle(
                accountID: accountID,
                bucketName: bucketName
            )
        } catch {
            sectionErrors["lifecycle"] = error.localizedDescription
        }
        do {
            notifications = try await api.fetchR2EventNotifications(
                accountID: accountID,
                bucketName: bucketName
            )
        } catch {
            sectionErrors["notifications"] = error.localizedDescription
        }
        accountUsage = try? await api.fetchR2Usage(accountID: accountID)
    }

    func setManagedDomain(enabled: Bool) async {
        await perform(
            kind: "r2_managed_domain",
            title: enabled ? "开启 R2 r2.dev 公开访问" : "关闭 R2 r2.dev 公开访问",
            detail: "桶 \(bucketName)"
        ) {
            self.managedDomain = try await self.api.updateR2ManagedDomain(
                accountID: self.accountID,
                bucketName: self.bucketName,
                enabled: enabled
            )
        }
    }

    func addCustomDomain(domain: String, zoneID: String) async {
        await perform(
            kind: "r2_custom_domain_add",
            title: "添加 R2 自定义域名",
            detail: "桶 \(bucketName) 添加 \(domain)"
        ) {
            try await self.api.addR2CustomDomain(
                accountID: self.accountID,
                bucketName: self.bucketName,
                domain: domain,
                zoneID: zoneID
            )
        }
    }

    func deleteCustomDomain(_ domain: CFR2CustomDomain) async {
        guard let name = domain.domain else { return }
        await perform(
            kind: "r2_custom_domain_delete",
            title: "删除 R2 自定义域名",
            detail: "桶 \(bucketName) 删除 \(name)"
        ) {
            try await self.api.deleteR2CustomDomain(
                accountID: self.accountID,
                bucketName: self.bucketName,
                domain: name
            )
        }
    }

    func saveCORS(rules: [CFJSONValue]) async {
        await perform(
            kind: "r2_cors_save",
            title: "保存 R2 CORS 规则",
            detail: "桶 \(bucketName)，\(rules.count) 条规则"
        ) {
            if rules.isEmpty {
                try await self.api.deleteR2CORS(
                    accountID: self.accountID,
                    bucketName: self.bucketName
                )
            } else {
                try await self.api.updateR2CORS(
                    accountID: self.accountID,
                    bucketName: self.bucketName,
                    rules: rules
                )
            }
        }
    }

    func saveLifecycle(rules: [CFJSONValue]) async {
        await perform(
            kind: "r2_lifecycle_save",
            title: "保存 R2 生命周期规则",
            detail: "桶 \(bucketName)，\(rules.count) 条规则"
        ) {
            try await self.api.updateR2Lifecycle(
                accountID: self.accountID,
                bucketName: self.bucketName,
                rules: rules
            )
        }
    }

    func deleteBucket() async -> Bool {
        let started = Date()
        do {
            try await api.deleteR2Bucket(accountID: accountID, bucketName: bucketName)
            api.recordHistory(
                kind: "r2_bucket_delete",
                title: "删除 R2 存储桶",
                detail: "桶 \(bucketName)",
                reversible: false
            )
            RemoteLog.shared.log(
                event: "r2_operation_succeeded",
                durationMs: Int(Date().timeIntervalSince(started) * 1000),
                detail: "r2_bucket_delete"
            )
            return true
        } catch {
            errorMessage = "删除失败（桶可能非空或权限不足）：\(error.localizedDescription)"
            RemoteLog.shared.log(
                event: "r2_operation_failed",
                level: "error",
                durationMs: Int(Date().timeIntervalSince(started) * 1000),
                detail: "r2_bucket_delete"
            )
            return false
        }
    }

    private func perform(
        kind: String,
        title: String,
        detail: String,
        operation: () async throws -> Void
    ) async {
        let started = Date()
        do {
            try await operation()
            api.recordHistory(
                kind: kind,
                title: title,
                detail: detail,
                reversible: false
            )
            RemoteLog.shared.log(
                event: "r2_operation_succeeded",
                durationMs: Int(Date().timeIntervalSince(started) * 1000),
                detail: kind
            )
            showToast("已完成")
            await load()
        } catch {
            errorMessage = error.localizedDescription
            RemoteLog.shared.log(
                event: "r2_operation_failed",
                level: "error",
                durationMs: Int(Date().timeIntervalSince(started) * 1000),
                detail: kind
            )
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

struct R2BucketDetailView: View {
    @StateObject private var vm: R2BucketViewModel
    let currentAccountID: String
    @Environment(\.dismiss) private var dismiss
    @State private var showAddDomain = false
    @State private var newDomain = ""
    @State private var newDomainZoneID = ""
    @State private var pendingDeleteDomain: CFR2CustomDomain?
    @State private var showDeleteBucket = false
    @State private var deleteConfirmText = ""
    @State private var rulesEditor: R2RulesEditorState?

    init(
        api: CloudflareAPI,
        accountID: String,
        bucketName: String,
        currentAccountID: String
    ) {
        _vm = StateObject(wrappedValue: R2BucketViewModel(
            api: api,
            accountID: accountID,
            bucketName: bucketName
        ))
        self.currentAccountID = currentAccountID
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )
    }

    var body: some View {
        List {
            Section(header: Text("存储桶")) {
                infoRow("名称", vm.bucketName)
                if let bucket = vm.bucket {
                    if let location = bucket.location {
                        infoRow("区域", location)
                    }
                    if let storageClass = bucket.storageClass {
                        infoRow("存储类别", storageClass)
                    }
                    if let created = bucket.creationDate {
                        infoRow("创建时间", String(created.prefix(10)))
                    }
                }
                if let error = vm.sectionErrors["bucket"] {
                    Text(error).font(.caption).foregroundColor(.orange)
                }
                if let usage = vm.accountUsage {
                    infoRow(
                        "账户 R2 用量（近24h）",
                        "\(Int(usage.objectCount)) 个对象 · \(Self.byteText(usage.totalSize))"
                    )
                }
                NavigationLink(destination: R2ObjectsView(
                    api: vm.api,
                    cloudflareAccountID: vm.accountID,
                    currentAccountID: currentAccountID,
                    bucketName: vm.bucketName,
                    publicBaseURL: vm.publicBaseURL
                )) {
                    Label("浏览与管理对象", systemImage: "folder.fill")
                }
            }

            Section(header: Text("公开访问")) {
                if let error = vm.sectionErrors["managed"] {
                    Text(error).font(.caption).foregroundColor(.orange)
                } else if let managed = vm.managedDomain {
                    Toggle(
                        "r2.dev 公开域名",
                        isOn: Binding(
                            get: { managed.enabled == true },
                            set: { enabled in
                                Task { await vm.setManagedDomain(enabled: enabled) }
                            }
                        )
                    )
                    if let domain = managed.domain {
                        infoRow("r2.dev 域名", domain)
                    }
                    Text("开启后任何人都能通过该域名读取桶内对象；r2.dev 有速率限制，正式使用建议自定义域名。")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            Section(header: Text("自定义域名（\(vm.customDomains.count)）")) {
                if let error = vm.sectionErrors["custom"] {
                    Text(error).font(.caption).foregroundColor(.orange)
                } else if vm.customDomains.isEmpty && !vm.isLoading {
                    Text("暂无自定义域名").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.customDomains) { domain in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(domain.domain ?? "—").font(.subheadline)
                            Text("\(domain.enabled == true ? "已启用" : "未启用") · \(domain.statusText)")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button(role: .destructive) {
                            pendingDeleteDomain = domain
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.plain)
                    }
                }
                Button {
                    showAddDomain = true
                } label: {
                    Label("添加自定义域名", systemImage: "plus")
                }
            }

            rulesSection(
                title: "CORS 规则",
                rules: vm.corsRules,
                error: vm.sectionErrors["cors"],
                kind: .cors
            )
            rulesSection(
                title: "生命周期规则",
                rules: vm.lifecycleRules,
                error: vm.sectionErrors["lifecycle"],
                kind: .lifecycle
            )

            Section(header: Text("事件通知（只读）")) {
                if let error = vm.sectionErrors["notifications"] {
                    Text(error).font(.caption).foregroundColor(.orange)
                } else if let queues = vm.notifications?.queues, !queues.isEmpty {
                    ForEach(Array(queues.enumerated()), id: \.offset) { _, queue in
                        Text(queue.displayText)
                            .font(.caption)
                            .textSelection(.enabled)
                    }
                } else {
                    Text("暂无事件通知配置").font(.caption).foregroundColor(.secondary)
                }
            }

            Section {
                Button(role: .destructive) {
                    deleteConfirmText = ""
                    showDeleteBucket = true
                } label: {
                    HStack {
                        Spacer()
                        Label("删除此存储桶", systemImage: "trash")
                        Spacer()
                    }
                }
            } footer: {
                Text("桶必须为空才能删除；非空时接口会拒绝。删除不可撤销。")
            }

            if vm.isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .navigationTitle(vm.bucketName)
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .task { await vm.load() }
        .refreshable { await vm.load() }
        .cfToast(vm.toast)
        .alert("操作失败", isPresented: errorBinding) {
            Button("好", role: .cancel) {}
        } message: {
            Text(vm.errorMessage ?? "")
        }
        .sheet(isPresented: $showAddDomain) {
            R2DomainAddView(api: vm.api) { domain, zoneID in
                Task { await vm.addCustomDomain(domain: domain, zoneID: zoneID) }
            }
        }
        .alert("删除存储桶", isPresented: $showDeleteBucket) {
            TextField("输入桶名确认", text: $deleteConfirmText)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                Task {
                    if await vm.deleteBucket() {
                        dismiss()
                    }
                }
            }
            .disabled(deleteConfirmText != vm.bucketName)
        } message: {
            Text("将永久删除桶「\(vm.bucketName)」。桶非空时接口会拒绝。请输入桶名确认。")
        }
        .confirmationDialog(
            "删除自定义域名？",
            isPresented: Binding(
                get: { pendingDeleteDomain != nil },
                set: { if !$0 { pendingDeleteDomain = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let domain = pendingDeleteDomain {
                    Task { await vm.deleteCustomDomain(domain) }
                }
                pendingDeleteDomain = nil
            }
            Button("取消", role: .cancel) { pendingDeleteDomain = nil }
        } message: {
            Text("删除后该域名将不再公开访问此桶。")
        }
        .sheet(item: $rulesEditor) { state in
            R2RulesEditorView(state: state) { rules in
                Task {
                    switch state.kind {
                    case .cors: await vm.saveCORS(rules: rules)
                    case .lifecycle: await vm.saveLifecycle(rules: rules)
                    }
                }
            }
        }
    }

    private func rulesSection(
        title: String,
        rules: [CFJSONValue],
        error: String?,
        kind: R2RulesKind
    ) -> some View {
        Section(header: Text("\(title)（\(rules.count)）")) {
            if let error = error {
                Text(error).font(.caption).foregroundColor(.orange)
            } else if rules.isEmpty {
                Text("暂无规则").font(.caption).foregroundColor(.secondary)
            }
            ForEach(Array(rules.enumerated()), id: \.offset) { index, rule in
                VStack(alignment: .leading, spacing: 2) {
                    Text(rule.objectValue?["id"]?.stringValue ?? "规则 \(index + 1)")
                        .font(.subheadline.weight(.medium))
                    Text(rule.displayText)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.secondary)
                        .lineLimit(4)
                        .textSelection(.enabled)
                }
            }
            Button {
                rulesEditor = R2RulesEditorState(kind: kind, rules: rules)
            } label: {
                Label("编辑\(title)（JSON）", systemImage: "square.and.pencil")
            }
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title).foregroundColor(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing).lineLimit(3)
        }
        .font(.caption)
    }

    static func byteText(_ bytes: Double) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(bytes))
    }
}

enum R2RulesKind {
    case cors
    case lifecycle

    var title: String {
        switch self {
        case .cors: return "CORS 规则"
        case .lifecycle: return "生命周期规则"
        }
    }

    var template: String {
        switch self {
        case .cors:
            return """
            [
              {
                "allowed": {
                  "origins": ["https://example.com"],
                  "methods": ["GET", "PUT"],
                  "headers": ["Content-Type"]
                },
                "exposeHeaders": ["ETag"],
                "maxAgeSeconds": 3600
              }
            ]
            """
        case .lifecycle:
            return """
            [
              {
                "id": "delete-after-30-days",
                "enabled": true,
                "conditions": { "prefix": "" },
                "deleteObjectsTransition": {
                  "condition": { "type": "Age", "maxAge": 2592000 }
                }
              }
            ]
            """
        }
    }
}

struct R2RulesEditorState: Identifiable {
    let id = UUID()
    let kind: R2RulesKind
    let rules: [CFJSONValue]
}

private struct R2RulesEditorView: View {
    let state: R2RulesEditorState
    let onSave: ([CFJSONValue]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var errorText: String?
    @State private var showConfirm = false

    init(state: R2RulesEditorState, onSave: @escaping ([CFJSONValue]) -> Void) {
        self.state = state
        self.onSave = onSave
        if state.rules.isEmpty {
            _text = State(initialValue: "[]")
        } else {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = (try? encoder.encode(state.rules)) ?? Data()
            _text = State(initialValue: String(data: data, encoding: .utf8) ?? "[]")
        }
    }

    var body: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 8) {
                Text("规则为 JSON 数组；保存将整体替换现有规则。清空为 [] 表示删除全部规则。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                TextEditor(text: $text)
                    .font(.system(size: 12, design: .monospaced))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.secondary.opacity(0.3))
                    )
                if let errorText = errorText {
                    Text(errorText).font(.caption).foregroundColor(.red)
                }
                Button("填入示例模板") {
                    text = state.kind.template
                }
                .font(.caption)
            }
            .padding()
            .navigationTitle("编辑\(state.kind.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") { validateAndConfirm() }
                }
            }
            .confirmationDialog(
                "整体替换\(state.kind.title)？",
                isPresented: $showConfirm,
                titleVisibility: .visible
            ) {
                Button("确认保存", role: .destructive) {
                    if let rules = parseRules() {
                        onSave(rules)
                        dismiss()
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("现有规则将被编辑器中的 JSON 整体替换。")
            }
        }
    }

    private func parseRules() -> [CFJSONValue]? {
        guard let data = text.data(using: .utf8),
              let rules = try? JSONDecoder().decode([CFJSONValue].self, from: data) else {
            errorText = "JSON 格式不正确：需要是规则数组 [ { ... } ]"
            return nil
        }
        errorText = nil
        return rules
    }

    private func validateAndConfirm() {
        if parseRules() != nil {
            showConfirm = true
        }
    }
}


private struct R2DomainAddView: View {
    let api: CloudflareAPI
    let onSave: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var domain = ""
    @State private var zones: [CFZone] = []
    @State private var zoneID = ""
    @State private var loadError: String?

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("自定义域名")) {
                    TextField("files.example.com", text: $domain)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                    if zones.isEmpty {
                        Text(loadError ?? "正在读取域名列表…")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        Picker("所属域名 Zone", selection: $zoneID) {
                            Text("请选择").tag("")
                            ForEach(zones) { zone in
                                Text(zone.name).tag(zone.id)
                            }
                        }
                    }
                }
                Section {
                    Text("域名所在 Zone 必须在同一 Cloudflare 账户下，接口要求同时提供 Zone。")
                        .font(.caption)
                        .foregroundColor(.secondary)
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
                        onSave(domain.trimmingCharacters(in: .whitespaces), zoneID)
                        dismiss()
                    }
                    .disabled(
                        domain.trimmingCharacters(in: .whitespaces).isEmpty
                            || zoneID.isEmpty
                    )
                }
            }
            .task {
                do {
                    zones = try await api.fetchZones()
                } catch {
                    loadError = "读取域名失败：\(error.localizedDescription)"
                }
            }
        }
    }
}
