import SwiftUI

/// 安全与规则：流量统计、防火墙规则、Page Rules、指定 URL 清缓存
struct SecurityView: View {
    @StateObject private var vm: SecurityViewModel

    @State private var showFirewallEditor = false
    @State private var showPageRuleEditor = false
    @State private var showPurgeURLs = false
    @State private var deletingFirewallRule: CFFirewallRule?
    @State private var deletingPageRule: CFPageRule?

    init(api: CloudflareAPI, zone: CFZone) {
        _vm = StateObject(wrappedValue: SecurityViewModel(api: api, zone: zone))
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )
    }

    var body: some View {
        List {
            Section(header: Text("现代规则")) {
                NavigationLink(destination: ModernRulesView(api: vm.api, zone: vm.zone)) {
                    HStack(spacing: 10) {
                        Image(systemName: "shield.lefthalf.filled").foregroundColor(CFTheme.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("WAF / 限流 / 重定向 / Transform")
                            Text("新规则优先用现代规则；下方旧式入口保留兼容")
                                .font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                    }
                }
            }

            Section(header: Text("流量概览（近 7 天）")) {
                if let stats = vm.analytics {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        StatCard(title: "请求数", value: formatCount(stats.requests?.total), color: CFTheme.orange, icon: "arrow.left.arrow.right")
                        StatCard(title: "缓存命中", value: formatCount(stats.requests?.cached), color: .green, icon: "checkmark.seal")
                        StatCard(title: "带宽", value: formatBytes(stats.bandwidth?.total), color: .blue, icon: "arrow.up.arrow.down")
                        StatCard(title: "威胁拦截", value: formatCount(stats.threats?.total), color: .red, icon: "shield.lefthalf.filled")
                    }
                    .padding(.vertical, 4)
                } else if vm.isLoading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else {
                    Text("暂无统计数据（可能需要额外权限）")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            Section(header: Text("旧式防火墙规则（\(vm.firewallRules.count)）")) {
                if vm.firewallRules.isEmpty && !vm.isLoading {
                    Text("暂无防火墙规则").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.firewallRules) { rule in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            StatusPill(
                                text: (rule.action ?? "—").uppercased(),
                                color: actionColor(rule.action),
                                systemImage: "shield"
                            )
                            if rule.paused == true {
                                StatusPill(text: "已暂停", color: .gray)
                            }
                            Spacer()
                            Text("优先级 \(rule.priority.map(String.init) ?? "—")")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        Text(rule.description ?? rule.filter?.expression ?? "无描述")
                            .font(.subheadline)
                            .lineLimit(2)
                        if let expression = rule.filter?.expression, expression != (rule.description ?? "") {
                            Text(expression)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .lineLimit(2)
                        }
                    }
                    .padding(.vertical, 3)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            deletingFirewallRule = rule
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
                Button {
                    showFirewallEditor = true
                } label: {
                    HStack {
                        Label("新建防火墙规则", systemImage: "plus.circle")
                        Spacer()
                    }
                }
            }

            Section(header: Text("旧式 Page Rules（\(vm.pageRules.count)）")) {
                if vm.pageRules.isEmpty && !vm.isLoading {
                    Text("暂无 Page Rules").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.pageRules) { rule in
                    HStack(spacing: 8) {
                        Image(systemName: rule.status == "active" ? "checkmark.circle.fill" : "pause.circle")
                            .foregroundColor(rule.status == "active" ? .green : .orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.pattern)
                                .font(.subheadline)
                                .lineLimit(1)
                            Text(rule.actions?.first?.id ?? "—")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        Task { await vm.togglePageRule(rule) }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            deletingPageRule = rule
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
                Button {
                    showPageRuleEditor = true
                } label: {
                    HStack {
                        Label("新建 Page Rule", systemImage: "plus.circle")
                        Spacer()
                    }
                }
            }

            Section(header: Text("缓存"), footer: Text("按 URL 精确清除指定资源的缓存，支持多个 URL。")) {
                Button {
                    showPurgeURLs = true
                } label: {
                    HStack {
                        Label("按 URL 清除缓存", systemImage: "flame")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary)
                    }
                }
            }
        }
        .navigationTitle("安全与规则")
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
        .alert("删除旧式防火墙规则", isPresented: Binding(
            get: { deletingFirewallRule != nil },
            set: { if !$0 { deletingFirewallRule = nil } }
        )) {
            Button("取消", role: .cancel) { deletingFirewallRule = nil }
            Button("删除", role: .destructive) {
                if let rule = deletingFirewallRule {
                    deletingFirewallRule = nil
                    Task { await vm.deleteFirewallRule(rule) }
                }
            }
        } message: {
            Text("删除后不可恢复。新规则建议改用现代规则，确定删除这条旧式规则吗？")
        }
        .alert("删除旧式 Page Rule", isPresented: Binding(
            get: { deletingPageRule != nil },
            set: { if !$0 { deletingPageRule = nil } }
        )) {
            Button("取消", role: .cancel) { deletingPageRule = nil }
            Button("删除", role: .destructive) {
                if let rule = deletingPageRule {
                    deletingPageRule = nil
                    Task { await vm.deletePageRule(rule) }
                }
            }
        } message: {
            Text("删除后不可恢复。确定删除这条旧式 Page Rule 吗？")
        }
        .sheet(isPresented: $showFirewallEditor) {
            FirewallRuleEditorView(vm: vm)
        }
        .sheet(isPresented: $showPageRuleEditor) {
            PageRuleEditorView(vm: vm)
        }
        .sheet(isPresented: $showPurgeURLs) {
            PurgeURLsView(vm: vm)
        }
    }

    private func actionColor(_ action: String?) -> Color {
        switch (action ?? "").lowercased() {
        case "block": return .red
        case "challenge", "js_challenge", "managed_challenge": return .orange
        case "allow": return .green
        case "log": return .blue
        default: return .secondary
        }
    }

    private func formatCount(_ value: Int?) -> String {
        guard let v = value else { return "—" }
        if v >= 1_000_000 { return String(format: "%.1fM", Double(v) / 1_000_000) }
        if v >= 1_000 { return String(format: "%.1fK", Double(v) / 1_000) }
        return "\(v)"
    }

    private func formatBytes(_ value: Int?) -> String {
        guard let v = value else { return "—" }
        if v >= 1_073_741_824 { return String(format: "%.2f GB", Double(v) / 1_073_741_824) }
        if v >= 1_048_576 { return String(format: "%.1f MB", Double(v) / 1_048_576) }
        if v >= 1_024 { return String(format: "%.1f KB", Double(v) / 1_024) }
        return "\(v) B"
    }
}

private struct StatCard: View {
    let title: String
    let value: String
    let color: Color
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.caption)
                Text(title).font(.caption).foregroundColor(.secondary)
            }
            Text(value)
                .font(.title3.weight(.bold))
                .foregroundColor(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(color.opacity(0.08))
        .cornerRadius(12)
    }
}

private struct FirewallRuleEditorView: View {
    @ObservedObject var vm: SecurityViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var action = "block"
    @State private var expression = ""
    @State private var description = ""
    @State private var saving = false

    private let actions = ["block", "challenge", "js_challenge", "managed_challenge", "allow", "log"]

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("动作")) {
                    Picker("动作", selection: $action) {
                        ForEach(actions, id: \.self) { Text($0).tag($0) }
                    }
                }
                Section(header: Text("匹配表达式"), footer: Text("例如：ip.src eq 1.2.3.4 或 http.request.uri.path contains \"/admin\"")) {
                    TextField("表达式", text: $expression)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }
                Section(header: Text("描述")) {
                    TextField("可选", text: $description)
                }
            }
            .navigationTitle("新建防火墙规则")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("创建") {
                        Task {
                            saving = true
                            defer { saving = false }
                            await vm.addFirewallRule(action: action, expression: expression, description: description)
                            if vm.errorMessage == nil { dismiss() }
                        }
                    }
                    .disabled(saving || expression.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

private struct PageRuleEditorView: View {
    @ObservedObject var vm: SecurityViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var pattern = ""
    @State private var actionID = "always_use_https"
    @State private var value = "on"
    @State private var saving = false

    private let presets: [(id: String, value: String, label: String)] = [
        ("always_use_https", "on", "始终使用 HTTPS"),
        ("ssl", "strict", "SSL 严格模式"),
        ("cache_level", "aggressive", "激进缓存"),
        ("browser_cache_ttl", "86400", "浏览器缓存 TTL")
    ]

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("URL 匹配"), footer: Text("例如：*example.com/* 或 example.com/blog/*")) {
                    TextField("匹配规则", text: $pattern)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }
                Section(header: Text("动作")) {
                    Picker("动作", selection: $actionID) {
                        ForEach(presets, id: \.id) { preset in
                            Text(preset.label).tag(preset.id)
                        }
                    }
                    .onChange(of: actionID) { _ in
                        value = presets.first { $0.id == actionID }?.value ?? "on"
                    }
                }
            }
            .navigationTitle("新建 Page Rule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("创建") {
                        Task {
                            saving = true
                            defer { saving = false }
                            await vm.addPageRule(pattern: pattern, actionID: actionID, value: value)
                            if vm.errorMessage == nil { dismiss() }
                        }
                    }
                    .disabled(saving || pattern.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

private struct PurgeURLsView: View {
    @ObservedObject var vm: SecurityViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var urlsText = ""
    @State private var saving = false

    var body: some View {
        NavigationView {
            VStack(spacing: 12) {
                Text("每行一个完整 URL，将精确清除这些资源的缓存。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                TextEditor(text: $urlsText)
                    .font(.system(size: 12, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .frame(minHeight: 200)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(uiColor: .separator).opacity(0.4)))

                Spacer()
            }
            .padding()
            .navigationTitle("按 URL 清缓存")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("清除") {
                        Task {
                            saving = true
                            defer { saving = false }
                            let urls = urlsText.split(whereSeparator: \.isNewline)
                                .map { $0.trimmingCharacters(in: .whitespaces) }
                                .filter { !$0.isEmpty }
                            await vm.purge(files: urls)
                            if vm.errorMessage == nil { dismiss() }
                        }
                    }
                    .disabled(saving || urlsText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
