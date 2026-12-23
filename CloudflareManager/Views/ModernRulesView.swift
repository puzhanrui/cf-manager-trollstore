import SwiftUI
import UIKit

struct ModernRulePhase: Identifiable {
    let id: String
    let title: String
    let detail: String
    let actions: [String]

    static let all: [ModernRulePhase] = [
        ModernRulePhase(
            id: "http_request_firewall_custom",
            title: "WAF 自定义规则",
            detail: "按表达式拦截、挑战、跳过或记录请求",
            actions: ["block", "challenge", "managed_challenge", "js_challenge", "skip", "log"]
        ),
        ModernRulePhase(
            id: "http_ratelimit",
            title: "限流规则",
            detail: "按特征、周期和阈值限制请求速率",
            actions: ["block", "challenge", "managed_challenge", "js_challenge", "log"]
        ),
        ModernRulePhase(
            id: "http_request_dynamic_redirect",
            title: "Redirect Rules 重定向",
            detail: "按表达式动态重定向到目标 URL",
            actions: ["redirect"]
        ),
        ModernRulePhase(
            id: "http_request_transform",
            title: "Transform：URL 重写",
            detail: "改写请求路径或查询字符串",
            actions: ["rewrite"]
        ),
        ModernRulePhase(
            id: "http_request_late_transform",
            title: "Transform：请求头",
            detail: "新增、修改或删除请求头",
            actions: ["rewrite"]
        ),
        ModernRulePhase(
            id: "http_response_headers_transform",
            title: "Transform：响应头",
            detail: "新增、修改或删除响应头",
            actions: ["rewrite"]
        )
    ]
}

@MainActor
final class ModernRulesViewModel: ObservableObject {
    @Published var entrypoints: [String: CFJSONValue] = [:]
    @Published var phaseErrors: [String: String] = [:]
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

    func rules(for phase: ModernRulePhase) -> [CFJSONValue] {
        entrypoints[phase.id]?.list("rules") ?? []
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        for phase in ModernRulePhase.all {
            do {
                if let entrypoint = try await api.fetchPhaseEntrypoint(
                    zoneID: zone.id, phase: phase.id
                ) {
                    entrypoints[phase.id] = entrypoint
                } else {
                    entrypoints.removeValue(forKey: phase.id)
                }
                phaseErrors.removeValue(forKey: phase.id)
            } catch {
                phaseErrors[phase.id] = "读取失败（需要对应规则权限，如 Zone WAF:Read / Rate Limiting:Read / Transform Rules:Read）：\(error.localizedDescription)"
            }
        }
    }

    private func backup(phase: ModernRulePhase, title: String) {
        let original = entrypoints[phase.id]?.prettyJSON ?? "（该阶段此前无入口规则集）"
        api.recordHistory(
            zoneID: zone.id,
            zoneName: zone.name,
            kind: "modern_rules",
            title: title,
            detail: "原规则集备份：\(original)",
            reversible: false
        )
    }

    func saveRule(phase: ModernRulePhase, existing: CFJSONValue?, body: CFJSONValue) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        backup(phase: phase, title: "\(phase.title) \(existing == nil ? "新建" : "修改")前备份")
        do {
            if let existing = existing, let ruleID = existing.str("id"),
               let rulesetID = entrypoints[phase.id]?.str("id") {
                _ = try await api.updatePhaseRule(
                    zoneID: zone.id, rulesetID: rulesetID, ruleID: ruleID, rule: body
                )
            } else {
                _ = try await api.createPhaseRule(
                    zoneID: zone.id,
                    phase: phase.id,
                    rulesetID: entrypoints[phase.id]?.str("id"),
                    rule: body
                )
            }
            showToast("规则已保存")
            await load()
        } catch {
            errorMessage = "保存规则失败：\(error.localizedDescription)"
        }
    }

    func deleteRule(phase: ModernRulePhase, rule: CFJSONValue) async {
        guard let ruleID = rule.str("id"),
              let rulesetID = entrypoints[phase.id]?.str("id"),
              !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        backup(phase: phase, title: "\(phase.title) 删除前备份")
        do {
            try await api.deletePhaseRule(
                zoneID: zone.id, rulesetID: rulesetID, ruleID: ruleID
            )
            showToast("规则已删除")
            await load()
        } catch {
            errorMessage = "删除规则失败：\(error.localizedDescription)"
        }
    }

    func toggleRule(phase: ModernRulePhase, rule: CFJSONValue) async {
        var body = rule.strippingReadOnlyKeys().obj
        body["enabled"] = .bool(!(rule.bool("enabled") ?? true))
        await saveRule(phase: phase, existing: rule, body: .object(body))
    }

    func reorder(phase: ModernRulePhase, orderedRules: [CFJSONValue]) async {
        guard let entrypoint = entrypoints[phase.id],
              let rulesetID = entrypoint.str("id"),
              !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        backup(phase: phase, title: "\(phase.title) 排序前备份")
        // 排序回写保留规则 id，只去掉版本类只读字段，避免变成新建规则。
        let rules = orderedRules.map { rule -> CFJSONValue in
            var object = rule.obj
            object.removeValue(forKey: "version")
            object.removeValue(forKey: "last_updated")
            object.removeValue(forKey: "ref")
            return .object(object)
        }
        var body: [String: CFJSONValue] = [
            "name": .string(entrypoint.str("name") ?? "default"),
            "kind": .string(entrypoint.str("kind") ?? "zone"),
            "phase": .string(phase.id),
            "rules": .array(rules)
        ]
        if let description = entrypoint.str("description") {
            body["description"] = .string(description)
        }
        do {
            _ = try await api.updateZoneRuleset(
                zoneID: zone.id, rulesetID: rulesetID, body: .object(body)
            )
            showToast("规则顺序已保存")
            await load()
        } catch {
            errorMessage = "保存顺序失败：\(error.localizedDescription)"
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

struct ModernRulesView: View {
    @StateObject private var vm: ModernRulesViewModel
    @State private var editorPhase: ModernRulePhase?
    @State private var editingRule: CFJSONValue?
    @State private var deleting: (phase: ModernRulePhase, rule: CFJSONValue)?
    @State private var orderDrafts: [String: [CFJSONValue]] = [:]

    init(api: CloudflareAPI, zone: CFZone) {
        _vm = StateObject(wrappedValue: ModernRulesViewModel(api: api, zone: zone))
    }

    var body: some View {
        List {
            Section {
                Text("现代规则按阶段（phase）执行。旧 Firewall Rules / Page Rules 入口仍保留在「安全与规则」页，并已标注旧式；新规则优先在这里建。")
                    .font(.caption).foregroundColor(.secondary)
            }
            ForEach(ModernRulePhase.all) { phase in
                phaseSection(phase)
            }
            if vm.isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .navigationTitle("现代规则 · \(vm.zone.name)")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .refreshable { await vm.load() }
        .task { await vm.load() }
        .cfToast(vm.toast)
        .alert("操作失败", isPresented: Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(vm.errorMessage ?? "")
        }
        .alert("删除规则", isPresented: Binding(
            get: { deleting != nil },
            set: { if !$0 { deleting = nil } }
        )) {
            Button("取消", role: .cancel) { deleting = nil }
            Button("删除", role: .destructive) {
                if let deleting = deleting {
                    Task { await vm.deleteRule(phase: deleting.phase, rule: deleting.rule) }
                }
                deleting = nil
            }
        } message: {
            Text("删除前会把原规则集备份到操作历史。")
        }
        .sheet(item: $editorPhase) { phase in
            ModernRuleEditorView(phase: phase, existing: editingRule) { body in
                Task { await vm.saveRule(phase: phase, existing: editingRule, body: body) }
            }
        }
        .onAppear {
            RemoteLog.shared.log(event: "page_view", detail: "modern_rules")
        }
    }

    @ViewBuilder
    private func phaseSection(_ phase: ModernRulePhase) -> some View {
        let rules = orderDrafts[phase.id] ?? vm.rules(for: phase)
        Section(header: Text("\(phase.title)（\(rules.count)）")) {
            Text(phase.detail).font(.caption2).foregroundColor(.secondary)
            if let error = vm.phaseErrors[phase.id] {
                Batch4ErrorText(message: error)
            }
            if rules.isEmpty && vm.phaseErrors[phase.id] == nil {
                Text("暂无规则").font(.caption).foregroundColor(.secondary)
            }
            ForEach(Array(rules.enumerated()), id: \.offset) { index, rule in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(rule.str("description") ?? "未命名规则")
                            .font(.subheadline.weight(.medium))
                            .lineLimit(2)
                        Spacer()
                        StatusPill(
                            text: rule.bool("enabled") == false ? "停用" : "启用",
                            color: rule.bool("enabled") == false ? .gray : .green
                        )
                        StatusPill(text: rule.str("action") ?? "?", color: CFTheme.orange)
                    }
                    Text(rule.str("expression") ?? "")
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if phase.id == "http_ratelimit", let rate = rule.child("ratelimit") {
                        Text(rateLimitSummary(rate))
                            .font(.caption2).foregroundColor(.secondary)
                    }
                    HStack(spacing: 14) {
                        Button("编辑") {
                            editingRule = rule
                            editorPhase = phase
                        }
                        Button(rule.bool("enabled") == false ? "启用" : "停用") {
                            Task { await vm.toggleRule(phase: phase, rule: rule) }
                        }
                        Button("上移") { move(phase: phase, index: index, by: -1) }
                            .disabled(index == 0)
                        Button("下移") { move(phase: phase, index: index, by: 1) }
                            .disabled(index >= rules.count - 1)
                        Spacer()
                        Button(role: .destructive) {
                            deleting = (phase, rule)
                        } label: {
                            Text("删除")
                        }
                    }
                    .font(.caption.weight(.semibold))
                }
                .padding(.vertical, 2)
            }
            if orderDrafts[phase.id] != nil {
                HStack(spacing: 16) {
                    Button("保存新顺序") {
                        let ordered = orderDrafts[phase.id] ?? []
                        orderDrafts.removeValue(forKey: phase.id)
                        Task { await vm.reorder(phase: phase, orderedRules: ordered) }
                    }
                    .font(.caption.weight(.semibold))
                    Button("放弃排序") {
                        orderDrafts.removeValue(forKey: phase.id)
                    }
                    .font(.caption)
                }
            }
            Button {
                editingRule = nil
                editorPhase = phase
            } label: {
                Label("新建\(phase.title)", systemImage: "plus")
            }
        }
    }

    private func move(phase: ModernRulePhase, index: Int, by offset: Int) {
        var rules = orderDrafts[phase.id] ?? vm.rules(for: phase)
        let target = index + offset
        guard rules.indices.contains(index), rules.indices.contains(target) else { return }
        rules.swapAt(index, target)
        orderDrafts[phase.id] = rules
    }

    private func rateLimitSummary(_ rate: CFJSONValue) -> String {
        let characteristics = rate.list("characteristics")
            .compactMap { $0.stringValue }
            .joined(separator: ", ")
        let period = rate.num("period").map { "\(Int($0)) 秒" } ?? "?"
        let requests = rate.num("requests_per_period").map { "\(Int($0)) 次" } ?? "?"
        let timeout = rate.num("mitigation_timeout").map { "封禁 \(Int($0)) 秒" } ?? ""
        return "特征 \(characteristics) · 每 \(period) 最多 \(requests) \(timeout)"
    }
}

private struct ModernRuleEditorView: View {
    let phase: ModernRulePhase
    let existing: CFJSONValue?
    let onSave: (CFJSONValue) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var description = ""
    @State private var expression = "true"
    @State private var action = ""
    @State private var enabled = true
    @State private var parametersJSON = "{}"
    @State private var characteristics = "ip.src, cf.colo.id"
    @State private var period = "60"
    @State private var requestsPerPeriod = "100"
    @State private var mitigationTimeout = "600"
    @State private var countingExpression = ""

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text(phase.title)) {
                    TextField("规则说明", text: $description)
                    Toggle("启用", isOn: $enabled)
                    Picker("动作", selection: $action) {
                        ForEach(phase.actions, id: \.self) { value in
                            Text(value).tag(value)
                        }
                    }
                }
                Section(header: Text("匹配表达式")) {
                    TextEditor(text: $expression)
                        .font(.system(.caption, design: .monospaced))
                        .frame(minHeight: 80)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Text("示例：(http.request.uri.path contains \"/admin\")、(ip.src in $list_name)、(http.host eq \"example.com\")")
                        .font(.caption2).foregroundColor(.secondary)
                }
                if phase.id == "http_ratelimit" {
                    Section(header: Text("限流参数")) {
                        TextField("特征，逗号分隔", text: $characteristics)
                            .autocapitalization(.none).disableAutocorrection(true)
                        TextField("周期（秒）", text: $period)
                            .keyboardType(.numberPad)
                        TextField("每周期最多请求", text: $requestsPerPeriod)
                            .keyboardType(.numberPad)
                        TextField("触发后处置时长（秒）", text: $mitigationTimeout)
                            .keyboardType(.numberPad)
                        TextField("计数表达式（可空）", text: $countingExpression)
                            .autocapitalization(.none).disableAutocorrection(true)
                    }
                }
                Section(header: Text("动作参数 action_parameters")) {
                    Batch4JSONEditor(title: "JSON 对象", text: $parametersJSON)
                    Button("填入当前动作模板") {
                        parametersJSON = Self.template(phase: phase, action: action)
                    }
                    .font(.caption.weight(.semibold))
                    Text("重定向填 from_value；URL 重写填 uri；请求/响应头填 headers。未知字段保存时原样保留。")
                        .font(.caption2).foregroundColor(.secondary)
                }
            }
            .navigationTitle(existing == nil ? "新建规则" : "编辑规则")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        if let body = makeBody() {
                            onSave(body)
                            dismiss()
                        }
                    }
                    .disabled(!isValid)
                }
            }
            .onAppear { populate() }
        }
    }

    private var isValid: Bool {
        !expression.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && CFJSONValue.parseJSON(parametersJSON)?.objectValue != nil
    }

    private func populate() {
        action = phase.actions.first ?? "block"
        parametersJSON = Self.template(phase: phase, action: action)
        guard let existing = existing else { return }
        description = existing.str("description") ?? ""
        expression = existing.str("expression") ?? "true"
        action = existing.str("action") ?? action
        enabled = existing.bool("enabled") ?? true
        if let parameters = existing.child("action_parameters") {
            parametersJSON = parameters.prettyJSON
        }
        if let rate = existing.child("ratelimit") {
            characteristics = rate.list("characteristics")
                .compactMap { $0.stringValue }
                .joined(separator: ", ")
            period = rate.num("period").map { String(Int($0)) } ?? period
            requestsPerPeriod = rate.num("requests_per_period").map { String(Int($0)) } ?? requestsPerPeriod
            mitigationTimeout = rate.num("mitigation_timeout").map { String(Int($0)) } ?? mitigationTimeout
            countingExpression = rate.str("counting_expression") ?? ""
        }
    }

    private func makeBody() -> CFJSONValue? {
        guard let parameters = CFJSONValue.parseJSON(parametersJSON),
              parameters.objectValue != nil else {
            return nil
        }
        var body = existing?.strippingReadOnlyKeys().obj ?? [:]
        body["description"] = .string(description)
        body["expression"] = .string(expression.trimmingCharacters(in: .whitespacesAndNewlines))
        body["action"] = .string(action)
        body["enabled"] = .bool(enabled)
        if parameters.obj.isEmpty {
            body.removeValue(forKey: "action_parameters")
        } else {
            body["action_parameters"] = parameters
        }
        if phase.id == "http_ratelimit" {
            var rate = existing?.child("ratelimit")?.obj ?? [:]
            rate["characteristics"] = .array(
                characteristics.split(separator: ",")
                    .map { .string($0.trimmingCharacters(in: .whitespaces)) }
                    .filter { !($0.stringValue ?? "").isEmpty }
            )
            rate["period"] = .number(Double(Int(period) ?? 60))
            rate["requests_per_period"] = .number(Double(Int(requestsPerPeriod) ?? 100))
            rate["mitigation_timeout"] = .number(Double(Int(mitigationTimeout) ?? 600))
            let counting = countingExpression.trimmingCharacters(in: .whitespacesAndNewlines)
            if counting.isEmpty {
                rate.removeValue(forKey: "counting_expression")
            } else {
                rate["counting_expression"] = .string(counting)
            }
            body["ratelimit"] = .object(rate)
        }
        return .object(body)
    }

    static func template(phase: ModernRulePhase, action: String) -> String {
        switch phase.id {
        case "http_request_dynamic_redirect":
            return """
            {
              "from_value": {
                "status_code": 301,
                "target_url": { "value": "https://example.com/new-path" },
                "preserve_query_string": true
              }
            }
            """
        case "http_request_transform":
            return """
            {
              "uri": {
                "path": { "value": "/new-path" },
                "query": { "value": "" }
              }
            }
            """
        case "http_request_late_transform", "http_response_headers_transform":
            return """
            {
              "headers": {
                "X-Example": { "operation": "set", "value": "example" }
              }
            }
            """
        default:
            if action == "skip" {
                return """
                {
                  "ruleset": "current",
                  "phases": ["http_ratelimit"],
                  "products": ["waf"]
                }
                """
            }
            return "{}"
        }
    }
}


// MARK: - IP 列表（账号级）

@MainActor
final class IPListsViewModel: ObservableObject {
    @Published var lists: [CFJSONValue] = []
    @Published var isLoading = false
    @Published var isWorking = false
    @Published var errorMessage: String?
    @Published var toast: String?

    let api: CloudflareAPI
    let accountID: String

    init(api: CloudflareAPI, accountID: String) {
        self.api = api
        self.accountID = accountID
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            lists = try await api.fetchRuleLists(accountID: accountID)
        } catch {
            errorMessage = "IP 列表读取失败（需要 Account Filter Lists:Read）：\(error.localizedDescription)"
        }
    }

    func create(name: String, description: String, kind: String) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            _ = try await api.createRuleList(
                accountID: accountID, name: name, kind: kind, description: description
            )
            showToast("列表已创建")
            await load()
        } catch {
            errorMessage = "创建列表失败：\(error.localizedDescription)"
        }
    }

    func update(list: CFJSONValue, description: String) async {
        guard let id = list.str("id"), !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            _ = try await api.updateRuleList(
                accountID: accountID, listID: id,
                name: list.str("name") ?? "", description: description
            )
            showToast("列表说明已更新")
            await load()
        } catch {
            errorMessage = "更新列表失败：\(error.localizedDescription)"
        }
    }

    func delete(list: CFJSONValue) async {
        guard let id = list.str("id"), !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await api.deleteRuleList(accountID: accountID, listID: id)
            showToast("列表已删除")
            await load()
        } catch {
            errorMessage = "删除列表失败（被规则引用时不能删）：\(error.localizedDescription)"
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

struct IPListsView: View {
    @StateObject private var vm: IPListsViewModel
    @State private var showCreate = false
    @State private var deleting: CFJSONValue?

    init(api: CloudflareAPI, accountID: String) {
        _vm = StateObject(wrappedValue: IPListsViewModel(api: api, accountID: accountID))
    }

    var body: some View {
        List {
            Section {
                Text("IP 列表可在 WAF / 限流表达式里用 $列表名 引用，如 (ip.src in $blocked_ips)。")
                    .font(.caption).foregroundColor(.secondary)
            }
            Section(header: Text("列表（\(vm.lists.count)）")) {
                if vm.lists.isEmpty && !vm.isLoading {
                    Text("暂无列表").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.lists.map { CFGenericItem(raw: $0) }) { item in
                    NavigationLink {
                        IPListItemsView(api: vm.api, accountID: vm.accountID, list: item.raw)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(item.raw.str("name") ?? "未命名")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                StatusPill(text: item.raw.str("kind") ?? "?", color: CFTheme.orange)
                            }
                            Text(listSubtitle(item.raw))
                                .font(.caption).foregroundColor(.secondary)
                                .lineLimit(2)
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            deleting = item.raw
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
                Button {
                    showCreate = true
                } label: {
                    Label("新建列表", systemImage: "plus")
                }
            }
            if vm.isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .navigationTitle("IP 列表")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .refreshable { await vm.load() }
        .task { await vm.load() }
        .cfToast(vm.toast)
        .alert("操作失败", isPresented: Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(vm.errorMessage ?? "")
        }
        .alert("删除 IP 列表", isPresented: Binding(
            get: { deleting != nil },
            set: { if !$0 { deleting = nil } }
        )) {
            Button("取消", role: .cancel) { deleting = nil }
            Button("删除", role: .destructive) {
                if let deleting = deleting {
                    Task { await vm.delete(list: deleting) }
                }
                deleting = nil
            }
        } message: {
            Text("删除后引用它的规则可能失效；被规则引用时 Cloudflare 会拒绝删除。")
        }
        .sheet(isPresented: $showCreate) {
            IPListCreateView { name, description, kind in
                Task { await vm.create(name: name, description: description, kind: kind) }
            }
        }
    }

    private func listSubtitle(_ list: CFJSONValue) -> String {
        let count = list.num("num_items").map { "\(Int($0)) 条" } ?? ""
        let description = list.str("description") ?? ""
        return [count, description].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

private struct IPListCreateView: View {
    let onSave: (String, String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var description = ""
    @State private var kind = "ip"

    var body: some View {
        NavigationView {
            Form {
                Section {
                    TextField("列表名（小写字母/数字/下划线）", text: $name)
                        .autocapitalization(.none).disableAutocorrection(true)
                    TextField("说明", text: $description)
                    Picker("类型", selection: $kind) {
                        Text("IP").tag("ip")
                        Text("ASN").tag("asn")
                        Text("主机名").tag("hostname")
                        Text("重定向").tag("redirect")
                    }
                }
            }
            .navigationTitle("新建 IP 列表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("创建") {
                        onSave(
                            name.trimmingCharacters(in: .whitespacesAndNewlines),
                            description,
                            kind
                        )
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

@MainActor
final class IPListItemsViewModel: ObservableObject {
    @Published var items: [CFJSONValue] = []
    @Published var isLoading = false
    @Published var isWorking = false
    @Published var errorMessage: String?
    @Published var toast: String?

    let api: CloudflareAPI
    let accountID: String
    let list: CFJSONValue

    init(api: CloudflareAPI, accountID: String, list: CFJSONValue) {
        self.api = api
        self.accountID = accountID
        self.list = list
    }

    var listID: String { list.str("id") ?? "" }
    var kind: String { list.str("kind") ?? "ip" }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            items = try await api.fetchRuleListItems(accountID: accountID, listID: listID)
        } catch {
            errorMessage = "条目读取失败：\(error.localizedDescription)"
        }
    }

    func add(valuesText: String, comment: String) async {
        let values = valuesText
            .split(whereSeparator: { $0 == "\n" || $0 == "," || $0 == " " })
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !values.isEmpty, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        let payload: [CFJSONValue] = values.map { value in
            var object: [String: CFJSONValue] = [:]
            switch kind {
            case "asn":
                object["asn"] = .number(Double(Int(value) ?? 0))
            case "hostname":
                object["hostname"] = .object(["url_hostname": .string(value)])
            default:
                object["ip"] = .string(value)
            }
            if !comment.isEmpty {
                object["comment"] = .string(comment)
            }
            return .object(object)
        }
        do {
            _ = try await api.createRuleListItems(
                accountID: accountID, listID: listID, items: payload
            )
            showToast("已添加 \(values.count) 条")
            await load()
        } catch {
            errorMessage = "添加条目失败：\(error.localizedDescription)"
        }
    }

    func delete(item: CFJSONValue) async {
        guard let id = item.str("id"), !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            _ = try await api.deleteRuleListItems(
                accountID: accountID, listID: listID, itemIDs: [id]
            )
            showToast("条目已删除")
            await load()
        } catch {
            errorMessage = "删除条目失败：\(error.localizedDescription)"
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

struct IPListItemsView: View {
    @StateObject private var vm: IPListItemsViewModel
    @State private var showAdd = false
    @State private var deletingItem: CFJSONValue?

    init(api: CloudflareAPI, accountID: String, list: CFJSONValue) {
        _vm = StateObject(wrappedValue: IPListItemsViewModel(
            api: api, accountID: accountID, list: list
        ))
    }

    var body: some View {
        List {
            Section(header: Text("条目（\(vm.items.count)）")) {
                if vm.items.isEmpty && !vm.isLoading {
                    Text("暂无条目").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.items.map { CFGenericItem(raw: $0) }) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(itemTitle(item.raw)).font(.subheadline.weight(.medium))
                        if let comment = item.raw.str("comment"), !comment.isEmpty {
                            Text(comment).font(.caption2).foregroundColor(.secondary)
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            deletingItem = item.raw
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
                Button {
                    showAdd = true
                } label: {
                    Label("批量添加条目", systemImage: "plus")
                }
            }
            if vm.isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .navigationTitle(vm.list.str("name") ?? "IP 列表")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .refreshable { await vm.load() }
        .task { await vm.load() }
        .cfToast(vm.toast)
        .alert("操作失败", isPresented: Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(vm.errorMessage ?? "")
        }

        .alert("删除 IP 列表条目", isPresented: Binding(
            get: { deletingItem != nil },
            set: { if !$0 { deletingItem = nil } }
        )) {
            Button("取消", role: .cancel) { deletingItem = nil }
            Button("删除", role: .destructive) {
                if let item = deletingItem {
                    deletingItem = nil
                    Task { await vm.delete(item: item) }
                }
            }
        } message: {
            Text("删除后引用这个列表的规则立即不再包含该条目。确定删除吗？")
        }
        .sheet(isPresented: $showAdd) {
            IPListItemAddView(kind: vm.kind) { values, comment in
                Task { await vm.add(valuesText: values, comment: comment) }
            }
        }
    }

    private func itemTitle(_ item: CFJSONValue) -> String {
        if let ip = item.str("ip") { return ip }
        if let asn = item.num("asn") { return "AS\(Int(asn))" }
        if let hostname = item.child("hostname")?.str("url_hostname") { return hostname }
        if let redirect = item.child("redirect") {
            let source = redirect.str("source_url") ?? ""
            let target = redirect.str("target_url") ?? ""
            return "\(source) → \(target)"
        }
        return item.str("id") ?? "条目"
    }
}

private struct IPListItemAddView: View {
    let kind: String
    let onSave: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var values = ""
    @State private var comment = ""

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text(kind == "ip" ? "IP / CIDR（每行一个）" : "条目（每行一个）")) {
                    TextEditor(text: $values)
                        .font(.system(.caption, design: .monospaced))
                        .frame(minHeight: 120)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    TextField("统一备注（可空）", text: $comment)
                }
            }
            .navigationTitle("批量添加条目")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("添加") {
                        onSave(values, comment)
                        dismiss()
                    }
                    .disabled(values.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

// MARK: - Turnstile（账号级）

@MainActor
final class TurnstileViewModel: ObservableObject {
    @Published var widgets: [CFJSONValue] = []
    @Published var isLoading = false
    @Published var isWorking = false
    @Published var errorMessage: String?
    @Published var toast: String?
    @Published var revealedSecret: RevealedSecret?

    let api: CloudflareAPI
    let accountID: String

    init(api: CloudflareAPI, accountID: String) {
        self.api = api
        self.accountID = accountID
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            widgets = try await api.fetchTurnstileWidgets(accountID: accountID)
        } catch {
            errorMessage = "Turnstile 读取失败（需要 Account Turnstile:Read）：\(error.localizedDescription)"
        }
    }

    func save(existing: CFJSONValue?, body: CFJSONValue) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let result: CFJSONValue?
            if let existing = existing, let sitekey = existing.str("sitekey") {
                result = try await api.updateTurnstileWidget(
                    accountID: accountID, sitekey: sitekey, body: body
                )
                showToast("Turnstile 站点已更新")
            } else {
                result = try await api.createTurnstileWidget(accountID: accountID, body: body)
                if let secret = result?.str("secret") {
                    revealedSecret = RevealedSecret(
                        title: "Turnstile Secret（只显示这一次）",
                        value: secret,
                        warning: "请立刻复制保存到你的服务端配置。关闭后 App 不保存，也不能再查看；丢失只能轮换。"
                    )
                } else {
                    showToast("Turnstile 站点已创建")
                }
            }
            api.recordHistory(
                kind: "turnstile",
                title: existing == nil ? "新建 Turnstile 站点" : "修改 Turnstile 站点",
                detail: "站点已保存（不记录 secret）",
                reversible: false
            )
            await load()
        } catch {
            errorMessage = "保存 Turnstile 失败：\(error.localizedDescription)"
        }
    }

    func rotateSecret(widget: CFJSONValue, invalidateImmediately: Bool) async {
        guard let sitekey = widget.str("sitekey"), !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let result = try await api.rotateTurnstileSecret(
                accountID: accountID,
                sitekey: sitekey,
                invalidateImmediately: invalidateImmediately
            )
            if let secret = result?.str("secret") {
                revealedSecret = RevealedSecret(
                    title: "新 Turnstile Secret（只显示这一次）",
                    value: secret,
                    warning: invalidateImmediately
                        ? "旧 secret 已立即失效，请马上更新服务端配置。"
                        : "旧 secret 在宽限期内仍可用，请尽快更新服务端配置。"
                )
            }
            await load()
        } catch {
            errorMessage = "轮换 secret 失败：\(error.localizedDescription)"
        }
    }

    func delete(widget: CFJSONValue) async {
        guard let sitekey = widget.str("sitekey"), !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await api.deleteTurnstileWidget(accountID: accountID, sitekey: sitekey)
            showToast("Turnstile 站点已删除")
            await load()
        } catch {
            errorMessage = "删除 Turnstile 失败：\(error.localizedDescription)"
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

struct TurnstileView: View {
    @StateObject private var vm: TurnstileViewModel
    @State private var showCreate = false
    @State private var editing: CFJSONValue?
    @State private var deleting: CFJSONValue?
    @State private var rotating: CFJSONValue?

    init(api: CloudflareAPI, accountID: String) {
        _vm = StateObject(wrappedValue: TurnstileViewModel(api: api, accountID: accountID))
    }

    var body: some View {
        List {
            Section(header: Text("站点（\(vm.widgets.count)）")) {
                if vm.widgets.isEmpty && !vm.isLoading {
                    Text("暂无 Turnstile 站点").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.widgets.map { CFGenericItem(raw: $0) }) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(item.raw.str("name") ?? "未命名站点")
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            StatusPill(text: item.raw.str("mode") ?? "?", color: CFTheme.orange)
                        }
                        Text(widgetSubtitle(item.raw))
                            .font(.caption).foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(item.raw.str("sitekey") ?? "")
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                        HStack(spacing: 16) {
                            Button("复制 Site Key") {
                                UIPasteboard.general.string = item.raw.str("sitekey") ?? ""
                                vm.showToast("Site Key 已复制")
                            }
                            Button("编辑") { editing = item.raw }
                            Button("轮换 Secret") { rotating = item.raw }
                            Spacer()
                            Button(role: .destructive) {
                                deleting = item.raw
                            } label: {
                                Text("删除")
                            }
                        }
                        .font(.caption.weight(.semibold))
                    }
                    .padding(.vertical, 2)
                }
                Button {
                    showCreate = true
                } label: {
                    Label("新建 Turnstile 站点", systemImage: "plus")
                }
            }
            if vm.isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .navigationTitle("Turnstile")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .refreshable { await vm.load() }
        .task { await vm.load() }
        .cfToast(vm.toast)
        .alert("操作失败", isPresented: Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(vm.errorMessage ?? "")
        }
        .alert("删除 Turnstile 站点", isPresented: Binding(
            get: { deleting != nil },
            set: { if !$0 { deleting = nil } }
        )) {
            Button("取消", role: .cancel) { deleting = nil }
            Button("删除", role: .destructive) {
                if let deleting = deleting {
                    Task { await vm.delete(widget: deleting) }
                }
                deleting = nil
            }
        } message: {
            Text("删除后，使用该 Site Key 的页面验证将失效。")
        }
        .alert("轮换 Turnstile Secret", isPresented: Binding(
            get: { rotating != nil },
            set: { if !$0 { rotating = nil } }
        )) {
            Button("取消", role: .cancel) { rotating = nil }
            Button("轮换（旧的宽限期）") {
                if let rotating = rotating {
                    Task { await vm.rotateSecret(widget: rotating, invalidateImmediately: false) }
                }
                rotating = nil
            }
            Button("轮换并立即失效旧的", role: .destructive) {
                if let rotating = rotating {
                    Task { await vm.rotateSecret(widget: rotating, invalidateImmediately: true) }
                }
                rotating = nil
            }
        } message: {
            Text("新 secret 只显示一次，请准备好保存位置。")
        }
        .sheet(isPresented: $showCreate) {
            TurnstileEditorView(existing: nil) { body in
                Task { await vm.save(existing: nil, body: body) }
            }
        }
        .sheet(item: Binding(
            get: { editing.map { CFGenericItem(raw: $0) } },
            set: { editing = $0?.raw }
        )) { item in
            TurnstileEditorView(existing: item.raw) { body in
                Task { await vm.save(existing: item.raw, body: body) }
            }
        }
        .sheet(item: $vm.revealedSecret) { secret in
            Batch4SecretRevealView(secret: secret)
        }
    }

    private func widgetSubtitle(_ widget: CFJSONValue) -> String {
        let domains = widget.list("domains").compactMap { $0.stringValue }.joined(separator: ", ")
        let clearance = widget.str("clearance_level") ?? ""
        return [domains, clearance].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

private struct TurnstileEditorView: View {
    let existing: CFJSONValue?
    let onSave: (CFJSONValue) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var domainsText = ""
    @State private var mode = "managed"
    @State private var botFightMode = false
    @State private var region = "world"

    var body: some View {
        NavigationView {
            Form {
                Section {
                    TextField("站点名", text: $name)
                    Picker("模式", selection: $mode) {
                        Text("托管 managed").tag("managed")
                        Text("非交互 non-interactive").tag("non-interactive")
                        Text("不可见 invisible").tag("invisible")
                    }
                    Toggle("Bot Fight Mode", isOn: $botFightMode)
                    Picker("区域", selection: $region) {
                        Text("全球 world").tag("world")
                        Text("中国 china").tag("china")
                    }
                }
                Section(header: Text("允许域名（每行一个）")) {
                    TextEditor(text: $domainsText)
                        .font(.system(.caption, design: .monospaced))
                        .frame(minHeight: 90)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }
            }
            .navigationTitle(existing == nil ? "新建 Turnstile" : "编辑 Turnstile")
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

    private var domains: [String] {
        domainsText.split(whereSeparator: { $0 == "\n" || $0 == "," || $0 == " " })
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && !domains.isEmpty
    }

    private func populate() {
        guard let existing = existing else { return }
        name = existing.str("name") ?? ""
        domainsText = existing.list("domains").compactMap { $0.stringValue }.joined(separator: "\n")
        mode = existing.str("mode") ?? "managed"
        botFightMode = existing.bool("bot_fight_mode") ?? false
        region = existing.str("region") ?? "world"
    }

    private func makeBody() -> CFJSONValue {
        var body = existing?.strippingReadOnlyKeys().obj ?? [:]
        body.removeValue(forKey: "secret")
        body["name"] = .string(name.trimmingCharacters(in: .whitespacesAndNewlines))
        body["domains"] = .array(domains.map { .string($0) })
        body["mode"] = .string(mode)
        body["bot_fight_mode"] = .bool(botFightMode)
        body["region"] = .string(region)
        return .object(body)
    }
}
