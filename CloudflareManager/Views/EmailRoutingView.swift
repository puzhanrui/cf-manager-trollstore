import SwiftUI

@MainActor
final class EmailRoutingViewModel: ObservableObject {
    @Published var settings: CFJSONValue?
    @Published var settingsError: String?
    @Published var addresses: [CFJSONValue] = []
    @Published var addressesError: String?
    @Published var rules: [CFJSONValue] = []
    @Published var rulesError: String?
    @Published var catchAll: CFJSONValue?
    @Published var catchAllError: String?
    @Published var dnsRecords: [CFDNSRecord] = []
    @Published var accountID = ""
    @Published var isLoading = false
    @Published var isWorking = false
    @Published var errorMessage: String?
    @Published var toast: String?

    let api: CloudflareAPI
    let zone: CFZone

    init(api: CloudflareAPI, zone: CFZone) {
        self.api = api
        self.zone = zone
    }

    /// 搜索结果等场合打码邮箱，避免完整地址出现在列表与日志里。
    static func maskedEmail(_ email: String) -> String {
        let parts = email.split(separator: "@", maxSplits: 1)
        guard parts.count == 2 else { return email }
        let local = String(parts[0])
        let head = local.prefix(1)
        return "\(head)***@\(parts[1])"
    }

    var enabled: Bool { settings?.bool("enabled") ?? false }
    var status: String { settings?.str("status") ?? "未知" }

    var requiredDNSLines: [(ok: Bool, text: String)] {
        let mxHosts = ["route1.mx.cloudflare.net", "route2.mx.cloudflare.net", "route3.mx.cloudflare.net"]
        var lines: [(Bool, String)] = []
        for host in mxHosts {
            let found = dnsRecords.contains {
                $0.type.uppercased() == "MX"
                    && ($0.name == zone.name || $0.name == "@")
                    && $0.content.lowercased().hasSuffix(host)
            }
            lines.append((found, "MX \(host)：\(found ? "已存在" : "缺失")"))
        }
        let spf = dnsRecords.contains {
            $0.type.uppercased() == "TXT"
                && ($0.name == zone.name || $0.name == "@")
                && $0.content.lowercased().contains("_spf.mx.cloudflare.net")
        }
        lines.append((spf, "SPF include:_spf.mx.cloudflare.net：\(spf ? "已存在" : "缺失")"))
        return lines
    }

    var dnsComplete: Bool { requiredDNSLines.allSatisfy { $0.ok } }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            if accountID.isEmpty {
                if let detail = try? await api.fetchZoneDetail(zoneID: zone.id),
                   let id = detail.account?.id, !id.isEmpty {
                    accountID = id
                } else {
                    accountID = try await api.fetchAccounts().first?.id ?? ""
                }
            }
        } catch {
            addressesError = "账户读取失败：\(error.localizedDescription)"
        }

        do {
            settings = try await api.fetchEmailRoutingSettings(zoneID: zone.id)
            settingsError = nil
        } catch {
            settings = nil
            settingsError = "状态读取失败（需要 Zone Email Routing Rules:Read）：\(error.localizedDescription)"
        }
        if !accountID.isEmpty {
            do {
                addresses = try await api.fetchEmailAddresses(accountID: accountID)
                addressesError = nil
            } catch {
                addresses = []
                addressesError = "目标地址读取失败（需要 Account Email Routing Addresses:Read）：\(error.localizedDescription)"
            }
        }
        do {
            rules = try await api.fetchEmailRules(zoneID: zone.id)
            rulesError = nil
        } catch {
            rules = []
            rulesError = "规则读取失败：\(error.localizedDescription)"
        }
        do {
            catchAll = try await api.fetchEmailCatchAll(zoneID: zone.id)
            catchAllError = nil
        } catch {
            catchAll = nil
            catchAllError = "Catch-all 读取失败：\(error.localizedDescription)"
        }
        dnsRecords = (try? await api.fetchRecords(zoneID: zone.id)) ?? []
    }

    private func run(_ title: String, _ op: () async throws -> Void) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await op()
            api.recordHistory(
                zoneID: zone.id,
                zoneName: zone.name,
                kind: "email_routing",
                title: title,
                detail: "操作成功并回读（不记录邮箱地址）",
                reversible: false
            )
            showToast("\(title)成功")
            await load()
        } catch {
            errorMessage = "\(title)失败：\(error.localizedDescription)"
        }
    }

    func enable() async {
        await run("启用 Email Routing") {
            _ = try await api.enableEmailRouting(zoneID: zone.id, zoneName: zone.name)
        }
    }

    func disable() async {
        await run("停用 Email Routing") {
            try await api.disableEmailRouting(zoneID: zone.id)
        }
    }

    func addAddress(_ email: String) async {
        await run("添加目标地址") {
            _ = try await api.createEmailAddress(accountID: accountID, email: email)
        }
    }

    func deleteAddress(_ address: CFJSONValue) async {
        guard let id = address.str("id") else { return }
        await run("删除目标地址") {
            try await api.deleteEmailAddress(accountID: accountID, addressID: id)
        }
    }

    func saveRule(existing: CFJSONValue?, body: CFJSONValue) async {
        if let existing = existing, let id = existing.str("id") {
            await run("修改转发规则") {
                _ = try await api.updateEmailRule(zoneID: zone.id, ruleID: id, body: body)
            }
        } else {
            await run("新建转发规则") {
                _ = try await api.createEmailRule(zoneID: zone.id, body: body)
            }
        }
    }

    func deleteRule(_ rule: CFJSONValue) async {
        guard let id = rule.str("id") else { return }
        await run("删除转发规则") {
            try await api.deleteEmailRule(zoneID: zone.id, ruleID: id)
        }
    }

    func toggleRule(_ rule: CFJSONValue) async {
        guard let id = rule.str("id") else { return }
        var body = rule.strippingReadOnlyKeys().obj
        body["enabled"] = .bool(!(rule.bool("enabled") ?? false))
        await run("切换转发规则状态") {
            _ = try await api.updateEmailRule(zoneID: zone.id, ruleID: id, body: .object(body))
        }
    }

    func saveCatchAll(body: CFJSONValue) async {
        await run("修改 Catch-all") {
            _ = try await api.updateEmailCatchAll(zoneID: zone.id, body: body)
        }
    }

    func showToast(_ message: String) {
        toast = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if toast == message { toast = nil }
        }
    }
}

struct EmailRoutingView: View {
    @StateObject private var vm: EmailRoutingViewModel
    @State private var showEnableConfirm = false
    @State private var showDisableConfirm = false
    @State private var showAddAddress = false
    @State private var editingRule: CFJSONValue?
    @State private var showNewRule = false
    @State private var showCatchAll = false
    @State private var deletingAddress: CFJSONValue?
    @State private var deletingRule: CFJSONValue?

    init(api: CloudflareAPI, zone: CFZone) {
        _vm = StateObject(wrappedValue: EmailRoutingViewModel(api: api, zone: zone))
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )
    }

    var body: some View {
        List {
            Section(header: Text("状态")) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(vm.enabled ? "Email Routing 已启用" : "Email Routing 未启用")
                            .font(.subheadline.weight(.semibold))
                        Text("状态：\(vm.status)")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    StatusPill(
                        text: vm.enabled ? "已启用" : "未启用",
                        color: vm.enabled ? .green : .orange
                    )
                }
                if let error = vm.settingsError {
                    Batch4ErrorText(message: error)
                }
                if vm.enabled {
                    Button(role: .destructive) {
                        showDisableConfirm = true
                    } label: {
                        Label("停用 Email Routing", systemImage: "envelope.badge")
                    }
                    .disabled(vm.isWorking)
                } else {
                    Button {
                        showEnableConfirm = true
                    } label: {
                        Label("启用并补齐 MX/SPF 记录", systemImage: "envelope.fill")
                    }
                    .disabled(vm.isWorking)
                }
            }

            Section(header: Text("所需 DNS 记录")) {
                ForEach(Array(vm.requiredDNSLines.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: line.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundColor(line.ok ? .green : .red)
                        Text(line.text).font(.caption)
                    }
                }
                if !vm.dnsComplete {
                    Button("一键补齐（Cloudflare 自动添加并锁定）") {
                        showEnableConfirm = true
                    }
                    .font(.caption.weight(.semibold))
                    .disabled(vm.isWorking)
                    Text("补齐会调用启用接口添加 route1/2/3 MX 与 SPF；已有其他 MX 时请先确认不会影响现有邮箱服务。")
                        .font(.caption2).foregroundColor(.orange)
                }
            }

            Section(header: Text("目标地址（\(vm.addresses.count)）")) {
                if let error = vm.addressesError {
                    Batch4ErrorText(message: error)
                }
                if vm.addresses.isEmpty && vm.addressesError == nil {
                    Text("暂无目标地址").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.addresses.map { CFGenericItem(raw: $0) }) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.raw.str("email") ?? "未知地址")
                                .font(.subheadline)
                                .lineLimit(1)
                            Text(verifiedText(item.raw))
                                .font(.caption2)
                                .foregroundColor(isVerified(item.raw) ? .green : .orange)
                        }
                        Spacer()
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            deletingAddress = item.raw
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
                Button {
                    showAddAddress = true
                } label: {
                    Label("添加目标地址", systemImage: "plus")
                }
                Text("添加后 Cloudflare 会发验证邮件，验证通过前转发不会投递。")
                    .font(.caption2).foregroundColor(.secondary)
            }

            Section(header: Text("转发规则（\(vm.rules.count)）")) {
                if let error = vm.rulesError {
                    Batch4ErrorText(message: error)
                }
                if vm.rules.isEmpty && vm.rulesError == nil {
                    Text("暂无转发规则").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.rules.map { CFGenericItem(raw: $0) }) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(item.raw.str("name") ?? "未命名规则")
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            StatusPill(
                                text: item.raw.bool("enabled") == true ? "启用" : "停用",
                                color: item.raw.bool("enabled") == true ? .green : .gray
                            )
                        }
                        Text(ruleSummary(item.raw))
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 16) {
                            Button("编辑") { editingRule = item.raw }
                            Button(item.raw.bool("enabled") == true ? "停用" : "启用") {
                                Task { await vm.toggleRule(item.raw) }
                            }
                            Button(role: .destructive) {
                                deletingRule = item.raw
                            } label: {
                                Text("删除")
                            }
                        }
                        .font(.caption.weight(.semibold))
                    }
                    .padding(.vertical, 2)
                }
                Button {
                    showNewRule = true
                } label: {
                    Label("新建转发规则", systemImage: "plus")
                }
            }

            Section(header: Text("Catch-all（未匹配邮件）")) {
                if let error = vm.catchAllError {
                    Batch4ErrorText(message: error)
                }
                if let catchAll = vm.catchAll {
                    HStack {
                        Text(catchAll.str("name") ?? "Catch-all")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        StatusPill(
                            text: catchAll.bool("enabled") == true ? "启用" : "停用",
                            color: catchAll.bool("enabled") == true ? .green : .gray
                        )
                    }
                    Text(ruleSummary(catchAll))
                        .font(.caption).foregroundColor(.secondary)
                    Button("修改 Catch-all") { showCatchAll = true }
                        .font(.caption.weight(.semibold))
                } else if vm.catchAllError == nil {
                    Text(vm.isLoading ? "读取中…" : "暂无 Catch-all 数据")
                        .font(.caption).foregroundColor(.secondary)
                }
            }

            if vm.isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .navigationTitle("Email Routing · \(vm.zone.name)")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .refreshable { await vm.load() }
        .task { await vm.load() }
        .cfToast(vm.toast)
        .alert("启用 Email Routing", isPresented: $showEnableConfirm) {
            Button("取消", role: .cancel) {}
            Button("启用并补齐记录") {
                Task { await vm.enable() }
            }
        } message: {
            Text("将为 \(vm.zone.name) 添加并锁定 Cloudflare 的 MX 与 SPF 记录。若域名已有其他邮箱服务，MX 冲突会影响收信，请确认后再启用。")
        }
        .alert("停用 Email Routing", isPresented: $showDisableConfirm) {
            Button("取消", role: .cancel) {}
            Button("确认停用", role: .destructive) {
                Task { await vm.disable() }
            }
        } message: {
            Text("停用后 \(vm.zone.name) 的转发规则将不再收信，相关 MX/SPF 记录可能被移除。此操作影响真实邮件投递。")
        }
        .alert("删除目标地址", isPresented: Binding(
            get: { deletingAddress != nil },
            set: { if !$0 { deletingAddress = nil } }
        )) {
            Button("取消", role: .cancel) { deletingAddress = nil }
            Button("删除", role: .destructive) {
                if let address = deletingAddress {
                    Task { await vm.deleteAddress(address) }
                }
                deletingAddress = nil
            }
        } message: {
            Text("删除后，转发到该地址的规则将无法投递。")
        }
        .alert("删除转发规则", isPresented: Binding(
            get: { deletingRule != nil },
            set: { if !$0 { deletingRule = nil } }
        )) {
            Button("取消", role: .cancel) { deletingRule = nil }
            Button("删除", role: .destructive) {
                if let rule = deletingRule {
                    Task { await vm.deleteRule(rule) }
                }
                deletingRule = nil
            }
        } message: {
            Text("删除后，匹配该规则的邮件将落入 Catch-all 或被丢弃。")
        }
        .alert("操作失败", isPresented: errorBinding) {
            Button("好", role: .cancel) {}
        } message: {
            Text(vm.errorMessage ?? "")
        }
        .sheet(isPresented: $showAddAddress) {
            EmailAddressCreateView { email in
                Task { await vm.addAddress(email) }
            }
        }
        .sheet(isPresented: $showNewRule) {
            EmailRuleEditorView(
                zoneName: vm.zone.name,
                existing: nil,
                addresses: vm.addresses
            ) { body in
                Task { await vm.saveRule(existing: nil, body: body) }
            }
        }
        .sheet(item: Binding(
            get: { editingRule.map { CFGenericItem(raw: $0) } },
            set: { editingRule = $0?.raw }
        )) { item in
            EmailRuleEditorView(
                zoneName: vm.zone.name,
                existing: item.raw,
                addresses: vm.addresses
            ) { body in
                Task { await vm.saveRule(existing: item.raw, body: body) }
            }
        }
        .sheet(isPresented: $showCatchAll) {
            EmailCatchAllEditorView(
                existing: vm.catchAll,
                addresses: vm.addresses
            ) { body in
                Task { await vm.saveCatchAll(body: body) }
            }
        }
        .onAppear {
            RemoteLog.shared.log(event: "page_view", detail: "email_routing")
        }
    }

    private func isVerified(_ address: CFJSONValue) -> Bool {
        if let verified = address.child("verified") {
            if verified.boolValue == true { return true }
            if let text = verified.stringValue, !text.isEmpty { return true }
        }
        return false
    }

    private func verifiedText(_ address: CFJSONValue) -> String {
        isVerified(address) ? "已验证" : "未验证，请查收验证邮件"
    }

    private func ruleSummary(_ rule: CFJSONValue) -> String {
        let matchers = rule.list("matchers").map { matcher -> String in
            if matcher.str("type") == "all" { return "全部邮件" }
            return matcher.str("value") ?? matcher.str("type") ?? "匹配条件"
        }
        let actions = rule.list("actions").map { action -> String in
            let type = action.str("type") ?? "动作"
            let values = action.list("value").compactMap { $0.stringValue }
            return values.isEmpty ? type : "\(type) → \(values.joined(separator: ", "))"
        }
        return "\(matchers.joined(separator: ", ")) ⇒ \(actions.joined(separator: "; "))"
    }
}

private struct EmailAddressCreateView: View {
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""

    var body: some View {
        NavigationView {
            Form {
                Section {
                    TextField("目标邮箱地址", text: $email)
                        .keyboardType(.emailAddress)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }
                Section {
                    Text("创建后需点击验证邮件里的链接。邮箱地址不会写入远程日志。")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            .navigationTitle("添加目标地址")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("添加") {
                        onSave(email.trimmingCharacters(in: .whitespacesAndNewlines))
                        dismiss()
                    }
                    .disabled(!email.contains("@"))
                }
            }
        }
    }
}

private struct EmailRuleEditorView: View {
    let zoneName: String
    let existing: CFJSONValue?
    let addresses: [CFJSONValue]
    let onSave: (CFJSONValue) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var customAddress = ""
    @State private var actionType = "forward"
    @State private var destination = ""
    @State private var workerName = ""
    @State private var enabled = true
    @State private var priority = "0"

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("规则")) {
                    TextField("规则名", text: $name)
                    TextField("自定义地址，如 info@\(zoneName)", text: $customAddress)
                        .keyboardType(.emailAddress)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Toggle("启用", isOn: $enabled)
                    TextField("优先级（数字越小越先）", text: $priority)
                        .keyboardType(.numberPad)
                }
                Section(header: Text("动作")) {
                    Picker("动作", selection: $actionType) {
                        Text("转发").tag("forward")
                        Text("丢弃").tag("drop")
                        Text("交给 Worker").tag("worker")
                    }
                    if actionType == "forward" {
                        if !addresses.isEmpty {
                            Picker("目标地址", selection: $destination) {
                                Text("请选择").tag("")
                                ForEach(addresses.map { CFGenericItem(raw: $0) }) { item in
                                    Text(item.raw.str("email") ?? item.id)
                                        .tag(item.raw.str("email") ?? "")
                                }
                            }
                        }
                        TextField("或手动填写目标邮箱", text: $destination)
                            .keyboardType(.emailAddress)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                    } else if actionType == "worker" {
                        TextField("Worker 脚本名", text: $workerName)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                    }
                }
            }
            .navigationTitle(existing == nil ? "新建转发规则" : "编辑转发规则")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        onSave(makeBody())
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
            .onAppear { populate() }
        }
    }

    private var isValid: Bool {
        guard customAddress.contains("@") else { return false }
        switch actionType {
        case "forward": return destination.contains("@")
        case "worker": return !workerName.isEmpty
        default: return true
        }
    }

    private func populate() {
        guard let existing = existing else {
            name = ""
            return
        }
        name = existing.str("name") ?? ""
        enabled = existing.bool("enabled") ?? true
        priority = existing.num("priority").map { String(Int($0)) } ?? "0"
        customAddress = existing.list("matchers").first?.str("value") ?? ""
        if let action = existing.list("actions").first {
            actionType = action.str("type") ?? "forward"
            let value = action.list("value").first?.stringValue ?? ""
            if actionType == "worker" {
                workerName = value
            } else {
                destination = value
            }
        }
    }

    private func makeBody() -> CFJSONValue {
        var body = existing?.strippingReadOnlyKeys().obj ?? [:]
        body["name"] = .string(name.isEmpty ? customAddress : name)
        body["enabled"] = .bool(enabled)
        body["priority"] = .number(Double(Int(priority) ?? 0))
        body["matchers"] = .array([
            .object([
                "type": .string("literal"),
                "field": .string("to"),
                "value": .string(customAddress.trimmingCharacters(in: .whitespacesAndNewlines))
            ])
        ])
        switch actionType {
        case "drop":
            body["actions"] = .array([.object(["type": .string("drop")])])
        case "worker":
            body["actions"] = .array([
                .object([
                    "type": .string("worker"),
                    "value": .array([.string(workerName.trimmingCharacters(in: .whitespacesAndNewlines))])
                ])
            ])
        default:
            body["actions"] = .array([
                .object([
                    "type": .string("forward"),
                    "value": .array([.string(destination.trimmingCharacters(in: .whitespacesAndNewlines))])
                ])
            ])
        }
        return .object(body)
    }
}

private struct EmailCatchAllEditorView: View {
    let existing: CFJSONValue?
    let addresses: [CFJSONValue]
    let onSave: (CFJSONValue) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var enabled = false
    @State private var actionType = "drop"
    @State private var destination = ""
    @State private var workerName = ""

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Toggle("启用 Catch-all", isOn: $enabled)
                    Picker("动作", selection: $actionType) {
                        Text("转发").tag("forward")
                        Text("丢弃").tag("drop")
                        Text("交给 Worker").tag("worker")
                    }
                    if actionType == "forward" {
                        if !addresses.isEmpty {
                            Picker("目标地址", selection: $destination) {
                                Text("请选择").tag("")
                                ForEach(addresses.map { CFGenericItem(raw: $0) }) { item in
                                    Text(item.raw.str("email") ?? item.id)
                                        .tag(item.raw.str("email") ?? "")
                                }
                            }
                        }
                        TextField("或手动填写目标邮箱", text: $destination)
                            .keyboardType(.emailAddress)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                    } else if actionType == "worker" {
                        TextField("Worker 脚本名", text: $workerName)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                    }
                }
            }
            .navigationTitle("修改 Catch-all")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        onSave(makeBody())
                        dismiss()
                    }
                    .disabled(actionType == "forward" && !destination.contains("@")
                              || actionType == "worker" && workerName.isEmpty)
                }
            }
            .onAppear {
                enabled = existing?.bool("enabled") ?? false
                if let action = existing?.list("actions").first {
                    actionType = action.str("type") ?? "drop"
                    let value = action.list("value").first?.stringValue ?? ""
                    if actionType == "worker" { workerName = value } else { destination = value }
                }
            }
        }
    }

    private func makeBody() -> CFJSONValue {
        var body = existing?.strippingReadOnlyKeys().obj ?? [:]
        body["name"] = .string(existing?.str("name") ?? "Catch-all")
        body["enabled"] = .bool(enabled)
        body["matchers"] = .array([.object(["type": .string("all")])])
        switch actionType {
        case "forward":
            body["actions"] = .array([
                .object([
                    "type": .string("forward"),
                    "value": .array([.string(destination.trimmingCharacters(in: .whitespacesAndNewlines))])
                ])
            ])
        case "worker":
            body["actions"] = .array([
                .object([
                    "type": .string("worker"),
                    "value": .array([.string(workerName.trimmingCharacters(in: .whitespacesAndNewlines))])
                ])
            ])
        default:
            body["actions"] = .array([.object(["type": .string("drop")])])
        }
        return .object(body)
    }
}
