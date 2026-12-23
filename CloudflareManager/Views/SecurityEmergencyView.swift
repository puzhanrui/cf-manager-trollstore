import SwiftUI

/// 安全与应急：Under Attack / 安全级别、IP 访问规则、Zone Lockdown
struct SecurityEmergencyView: View {
    @StateObject private var vm: SecurityEmergencyViewModel

    @State private var showIPEditor = false
    @State private var showLockdownEditor = false
    @State private var deletingIPRule: CFIPAccessRule?
    @State private var deletingLockdown: CFZoneLockdown?

    init(api: CloudflareAPI, zone: CFZone) {
        _vm = StateObject(wrappedValue: SecurityEmergencyViewModel(api: api, zone: zone))
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )
    }

    private let levels: [(value: String, label: String)] = [
        ("off", "关闭（不拦截）"),
        ("essentially_off", "基本关闭"),
        ("low", "低"),
        ("medium", "中（默认）"),
        ("high", "高"),
        ("under_attack", "我正在受到攻击")
    ]

    var body: some View {
        List {
            Section(header: Text("应急防护"),
                    footer: Text("「我正在受到攻击」会对所有访问者展示挑战页；攻击结束后记得调回。")) {
                HStack {
                    Label("当前安全级别", systemImage: "shield.lefthalf.filled")
                    Spacer()
                    StatusPill(
                        text: levelLabel(vm.securityLevel),
                        color: vm.securityLevel == "under_attack" ? .red : .orange
                    )
                }
                Picker("安全级别", selection: securityLevelBinding) {
                    ForEach(levels, id: \.value) { level in
                        Text(level.label).tag(level.value)
                    }
                }
                if vm.securityLevel != "under_attack" {
                    Button {
                        Task { await vm.setSecurityLevel("under_attack") }
                    } label: {
                        HStack {
                            Spacer()
                            Label("一键开启 Under Attack 模式", systemImage: "exclamationmark.triangle.fill")
                            Spacer()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                } else {
                    Button {
                        Task { await vm.setSecurityLevel("medium") }
                    } label: {
                        HStack {
                            Spacer()
                            Label("退出 Under Attack 模式", systemImage: "checkmark.shield")
                            Spacer()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                }
            }

            Section(header: Text("IP 访问规则（\(vm.ipRules.count)）"),
                    footer: Text("按 IP、IP 段、ASN 或国家/地区放行、拦截或挑战访问者。")) {
                if vm.ipRules.isEmpty && !vm.isLoading {
                    Text("暂无 IP 访问规则").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.ipRules) { rule in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            StatusPill(
                                text: ipModeLabel(rule.mode),
                                color: ipModeColor(rule.mode),
                                systemImage: "hand.raised"
                            )
                            Text("\(rule.configuration?.target ?? "") \(rule.configuration?.value ?? "")")
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            Spacer()
                        }
                        if let notes = rule.notes, !notes.isEmpty {
                            Text(notes).font(.caption2).foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 3)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            deletingIPRule = rule
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
                Button {
                    showIPEditor = true
                } label: {
                    Label("添加 IP 访问规则", systemImage: "plus.circle")
                }
            }

            Section(header: Text("Zone Lockdown（\(vm.lockdowns.count)）"),
                    footer: Text("只允许指定 IP 访问受保护的 URL，其余访问者会被拦截。")) {
                if vm.lockdowns.isEmpty && !vm.isLoading {
                    Text("暂无 Zone Lockdown").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.lockdowns) { item in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.description ?? "未命名规则")
                            .font(.subheadline.weight(.medium))
                        if let urls = item.urls, !urls.isEmpty {
                            Text(urls.joined(separator: " , "))
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .lineLimit(2)
                        }
                        Text("允许 IP：" + (item.configurations ?? []).compactMap { $0.value }.joined(separator: ", "))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                    .padding(.vertical, 3)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            deletingLockdown = item
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
                Button {
                    showLockdownEditor = true
                } label: {
                    Label("新建 Zone Lockdown", systemImage: "plus.circle")
                }
            }
        }
        .navigationTitle("安全与应急")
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
        .alert("删除 IP 访问规则", isPresented: Binding(
            get: { deletingIPRule != nil },
            set: { if !$0 { deletingIPRule = nil } }
        )) {
            Button("取消", role: .cancel) { deletingIPRule = nil }
            Button("删除", role: .destructive) {
                if let rule = deletingIPRule {
                    deletingIPRule = nil
                    Task { await vm.deleteIPRule(rule) }
                }
            }
        } message: {
            Text("删除后这条拦截/挑战/放行规则立即失效。确定删除吗？")
        }
        .alert("删除 Zone Lockdown", isPresented: Binding(
            get: { deletingLockdown != nil },
            set: { if !$0 { deletingLockdown = nil } }
        )) {
            Button("取消", role: .cancel) { deletingLockdown = nil }
            Button("删除", role: .destructive) {
                if let item = deletingLockdown {
                    deletingLockdown = nil
                    Task { await vm.deleteLockdown(item) }
                }
            }
        } message: {
            Text("删除后受限 URL 不再只允许指定 IP 访问。确定删除吗？")
        }
        .sheet(isPresented: $showIPEditor) {
            IPAccessRuleEditorView(vm: vm)
        }
        .sheet(isPresented: $showLockdownEditor) {
            ZoneLockdownEditorView(vm: vm)
        }
    }

    private var securityLevelBinding: Binding<String> {
        Binding(
            get: { vm.securityLevel },
            set: { newValue in
                Task { await vm.setSecurityLevel(newValue) }
            }
        )
    }

    private func levelLabel(_ value: String) -> String {
        levels.first { $0.value == value }?.label ?? value
    }

    private func ipModeLabel(_ mode: String?) -> String {
        switch (mode ?? "").lowercased() {
        case "block": return "拦截"
        case "challenge": return "挑战"
        case "js_challenge": return "JS 挑战"
        case "managed_challenge": return "托管挑战"
        case "whitelist", "allow": return "放行"
        default: return mode ?? "—"
        }
    }

    private func ipModeColor(_ mode: String?) -> Color {
        switch (mode ?? "").lowercased() {
        case "block": return .red
        case "challenge", "js_challenge", "managed_challenge": return .orange
        case "whitelist", "allow": return .green
        default: return .gray
        }
    }
}

private struct IPAccessRuleEditorView: View {
    @ObservedObject var vm: SecurityEmergencyViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var mode = "block"
    @State private var target = "ip"
    @State private var value = ""
    @State private var notes = ""
    @State private var saving = false

    private let modes: [(value: String, label: String)] = [
        ("block", "拦截"),
        ("challenge", "挑战"),
        ("js_challenge", "JS 挑战"),
        ("managed_challenge", "托管挑战"),
        ("whitelist", "放行")
    ]

    private let targets: [(value: String, label: String)] = [
        ("ip", "IP 地址"),
        ("ip_range", "IP 段 (CIDR)"),
        ("asn", "ASN"),
        ("country", "国家/地区代码")
    ]

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("动作")) {
                    Picker("模式", selection: $mode) {
                        ForEach(modes, id: \.value) { item in
                            Text(item.label).tag(item.value)
                        }
                    }
                }
                Section(header: Text("目标"),
                        footer: Text("例：IP 为 1.2.3.4；IP 段为 1.2.3.0/24；ASN 为 13335；国家为 CN")) {
                    Picker("类型", selection: $target) {
                        ForEach(targets, id: \.value) { item in
                            Text(item.label).tag(item.value)
                        }
                    }
                    TextField("值", text: $value)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }
                Section(header: Text("备注")) {
                    TextField("可选", text: $notes)
                }
            }
            .navigationTitle("添加 IP 访问规则")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("添加") {
                        Task {
                            saving = true
                            defer { saving = false }
                            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                            if await vm.addIPRule(mode: mode, target: target, value: trimmed, notes: notes) {
                                dismiss()
                            }
                        }
                    }
                    .disabled(saving || value.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

private struct ZoneLockdownEditorView: View {
    @ObservedObject var vm: SecurityEmergencyViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var desc = ""
    @State private var urlsText = ""
    @State private var ipsText = ""
    @State private var saving = false

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("描述")) {
                    TextField("如：后台仅允许公司 IP", text: $desc)
                }
                Section(header: Text("URL（每行一个）"),
                        footer: Text("例如：example.com/admin/*")) {
                    TextEditor(text: $urlsText)
                        .font(.system(size: 13, design: .monospaced))
                        .frame(minHeight: 90)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }
                Section(header: Text("允许的 IP（每行一个）"),
                        footer: Text("例如：1.2.3.4 或 1.2.3.0/24")) {
                    TextEditor(text: $ipsText)
                        .font(.system(size: 13, design: .monospaced))
                        .frame(minHeight: 90)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }
            }
            .navigationTitle("新建 Zone Lockdown")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("创建") {
                        Task {
                            saving = true
                            defer { saving = false }
                            let urls = urlsText.split(whereSeparator: \.isNewline)
                                .map { $0.trimmingCharacters(in: .whitespaces) }
                                .filter { !$0.isEmpty }
                            let ips = ipsText.split(whereSeparator: \.isNewline)
                                .map { $0.trimmingCharacters(in: .whitespaces) }
                                .filter { !$0.isEmpty }
                            if await vm.addLockdown(description: desc, urls: urls, ips: ips) {
                                dismiss()
                            }
                        }
                    }
                    .disabled(saving || urlsText.trimmingCharacters(in: .whitespaces).isEmpty
                             || ipsText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
