import SwiftUI

/// 缓存与性能：缓存级别、浏览器 TTL、压缩与优化开关、Cache Rules
struct CachePerformanceView: View {
    @StateObject private var vm: CachePerformanceViewModel

    @State private var showRuleEditor = false
    @State private var deletingRule: CFCacheRule?

    init(api: CloudflareAPI, zone: CFZone) {
        _vm = StateObject(wrappedValue: CachePerformanceViewModel(api: api, zone: zone))
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )
    }

    private let cacheLevels: [(value: String, label: String)] = [
        ("bypass", "绕过缓存"),
        ("basic", "基本"),
        ("simplified", "简化"),
        ("aggressive", "激进")
    ]

    private let ttlOptions: [(value: Int, label: String)] = [
        (0, "遵循源站"),
        (60, "1 分钟"),
        (300, "5 分钟"),
        (600, "10 分钟"),
        (1800, "30 分钟"),
        (3600, "1 小时"),
        (7200, "2 小时"),
        (14400, "4 小时"),
        (28800, "8 小时"),
        (43200, "12 小时"),
        (86400, "1 天"),
        (604800, "1 周"),
        (2592000, "30 天")
    ]

    private let polishOptions: [(value: String, label: String)] = [
        ("off", "关闭"),
        ("lossless", "无损"),
        ("lossy", "有损")
    ]

    var body: some View {
        List {
            Section(header: Text("缓存级别")) {
                Picker("缓存级别", selection: cacheLevelBinding) {
                    ForEach(cacheLevels, id: \.value) { item in
                        Text(item.label).tag(item.value)
                    }
                }
            }

            Section(header: Text("浏览器缓存 TTL"),
                    footer: Text("决定浏览器缓存资源的时长；「遵循源站」表示按源站响应头。")) {
                Picker("浏览器缓存 TTL", selection: browserTTLBinding) {
                    ForEach(ttlOptions, id: \.value) { item in
                        Text(item.label).tag(item.value)
                    }
                }
            }

            Section(header: Text("性能开关")) {
                Toggle("Brotli 压缩", isOn: onOffBinding("brotli"))
                Toggle("HTTP/3", isOn: onOffBinding("http3"))
                Toggle("0-RTT 连接恢复", isOn: onOffBinding("0rtt"))
                Toggle("Early Hints", isOn: onOffBinding("early_hints"))
                Toggle("Rocket Loader", isOn: onOffBinding("rocket_loader"))
            }

            Section(header: Text("图片优化")) {
                Picker("Polish", selection: polishBinding) {
                    ForEach(polishOptions, id: \.value) { item in
                        Text(item.label).tag(item.value)
                    }
                }
                Toggle("Mirage", isOn: onOffBinding("mirage"))
            }

            Section(header: Text("缓存规则 Cache Rules（\(vm.rules.count)）"),
                    footer: Text("通过表达式匹配请求，精细控制是否缓存及边缘 TTL。")) {
                if vm.rules.isEmpty && !vm.isLoading {
                    Text("暂无缓存规则").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.rules) { rule in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: rule.enabled == false ? "pause.circle" : "bolt.circle.fill")
                                .foregroundColor(rule.enabled == false ? .orange : .green)
                            Text(rule.description ?? rule.expression ?? "未命名规则")
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            Spacer()
                        }
                        if let expression = rule.expression, !expression.isEmpty {
                            Text(expression)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .lineLimit(2)
                        }
                    }
                    .padding(.vertical, 3)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            deletingRule = rule
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
                Button {
                    showRuleEditor = true
                } label: {
                    Label("新建缓存规则", systemImage: "plus.circle")
                }
            }
        }
        .navigationTitle("缓存与性能")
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
        .alert("删除缓存规则", isPresented: Binding(
            get: { deletingRule != nil },
            set: { if !$0 { deletingRule = nil } }
        )) {
            Button("取消", role: .cancel) { deletingRule = nil }
            Button("删除", role: .destructive) {
                if let rule = deletingRule {
                    deletingRule = nil
                    Task { await vm.deleteCacheRule(rule) }
                }
            }
        } message: {
            Text("删除后不可恢复，确定删除这条缓存规则吗？")
        }
        .sheet(isPresented: $showRuleEditor) {
            CacheRuleEditorView(vm: vm)
        }
    }

    private var cacheLevelBinding: Binding<String> {
        Binding(
            get: { vm.setting("cache_level")?.value.description ?? "basic" },
            set: { newValue in
                Task { await vm.update(id: "cache_level", value: .string(newValue)) }
            }
        )
    }

    private var polishBinding: Binding<String> {
        Binding(
            get: { vm.setting("polish")?.value.description ?? "off" },
            set: { newValue in
                Task { await vm.update(id: "polish", value: .string(newValue)) }
            }
        )
    }

    private var browserTTLBinding: Binding<Int> {
        Binding(
            get: { Int(vm.setting("browser_cache_ttl")?.value.description ?? "0") ?? 0 },
            set: { newValue in
                Task { await vm.update(id: "browser_cache_ttl", value: .int(newValue)) }
            }
        )
    }

    private func onOffBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { vm.setting(id)?.value.description == "on" },
            set: { newValue in
                Task { await vm.update(id: id, value: .string(newValue ? "on" : "off")) }
            }
        )
    }
}

private struct CacheRuleEditorView: View {
    @ObservedObject var vm: CachePerformanceViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var expression = ""
    @State private var desc = ""
    @State private var bypass = false
    @State private var edgeTTLText = "86400"
    @State private var browserTTLText = "0"
    @State private var saving = false

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("匹配表达式"),
                        footer: Text("例：http.request.uri.path contains \"/api\" 或 http.host eq \"example.com\"")) {
                    TextField("表达式", text: $expression)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }
                Section(header: Text("描述")) {
                    TextField("可选", text: $desc)
                }
                Section(header: Text("缓存行为")) {
                    Toggle("绕过缓存（不缓存匹配的请求）", isOn: $bypass)
                    if !bypass {
                        TextField("边缘缓存 TTL（秒）", text: $edgeTTLText)
                            .keyboardType(.numberPad)
                        TextField("浏览器 TTL（秒，0 表示不覆盖）", text: $browserTTLText)
                            .keyboardType(.numberPad)
                    }
                }
            }
            .navigationTitle("新建缓存规则")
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
                            let edge = Int(edgeTTLText.trimmingCharacters(in: .whitespaces)) ?? 86400
                            let browser = Int(browserTTLText.trimmingCharacters(in: .whitespaces)) ?? 0
                            let ok = await vm.addCacheRule(
                                expression: expression.trimmingCharacters(in: .whitespacesAndNewlines),
                                description: desc,
                                bypass: bypass,
                                edgeTTL: edge,
                                browserTTL: browser
                            )
                            if ok { dismiss() }
                        }
                    }
                    .disabled(saving || expression.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
