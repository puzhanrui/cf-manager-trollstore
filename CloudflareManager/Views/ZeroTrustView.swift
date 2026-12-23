import SwiftUI
import UIKit

@MainActor
final class ZeroTrustViewModel: ObservableObject {
    @Published var accountID: String
    @Published var tunnels: [CFJSONValue] = []
    @Published var tunnelsError: String?
    @Published var apps: [CFJSONValue] = []
    @Published var appsError: String?
    @Published var organization: CFJSONValue?
    @Published var gatewayRuleCount: Int?
    @Published var gatewayListCount: Int?
    @Published var deviceCount: Int?
    @Published var reusablePolicyCount: Int?
    @Published var overviewErrors: [String] = []
    @Published var isLoading = false
    @Published var isWorking = false
    @Published var errorMessage: String?
    @Published var toast: String?
    @Published var createdTunnelToken: String?

    let api: CloudflareAPI

    init(api: CloudflareAPI, accountID: String) {
        self.api = api
        self.accountID = accountID
    }

    var onlineTunnelCount: Int {
        tunnels.filter {
            let status = ($0.str("status") ?? "").lowercased()
            return status == "healthy" || status == "degraded"
        }.count
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            if accountID.isEmpty {
                accountID = try await api.fetchAccounts().first?.id ?? ""
            }
        } catch {
            errorMessage = "账户读取失败：\(error.localizedDescription)"
            return
        }
        guard !accountID.isEmpty else {
            errorMessage = "未找到 Cloudflare 账户"
            return
        }
        do {
            tunnels = try await api.fetchTunnels(accountID: accountID)
            tunnelsError = nil
        } catch {
            tunnels = []
            tunnelsError = "Tunnel 读取失败（需要 Cloudflare Tunnel:Read）：\(error.localizedDescription)"
        }
        do {
            apps = try await api.fetchAccessApps(accountID: accountID)
            appsError = nil
        } catch {
            apps = []
            appsError = "Access 应用读取失败（需要 Access: Apps and Policies:Read）：\(error.localizedDescription)"
        }
        overviewErrors = []
        do {
            organization = try await api.fetchAccessOrganization(accountID: accountID)
        } catch {
            organization = nil
            overviewErrors.append("组织信息：\(error.localizedDescription)")
        }
        do {
            gatewayRuleCount = try await api.fetchGatewayRules(accountID: accountID).count
        } catch {
            gatewayRuleCount = nil
            overviewErrors.append("Gateway 规则（需要 Zero Trust:Read）：\(error.localizedDescription)")
        }
        do {
            gatewayListCount = try await api.fetchGatewayLists(accountID: accountID).count
        } catch {
            gatewayListCount = nil
            overviewErrors.append("Gateway 列表：\(error.localizedDescription)")
        }
        do {
            deviceCount = try await api.fetchZeroTrustDevices(accountID: accountID).count
        } catch {
            deviceCount = nil
            overviewErrors.append("设备：\(error.localizedDescription)")
        }
        do {
            reusablePolicyCount = try await api.fetchReusableAccessPolicies(accountID: accountID).count
        } catch {
            reusablePolicyCount = nil
            overviewErrors.append("可复用策略：\(error.localizedDescription)")
        }
    }

    func createTunnel(name: String) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let result = try await api.createTunnel(accountID: accountID, name: name)
            createdTunnelToken = result?.str("token")
            api.recordHistory(
                kind: "tunnel",
                title: "新建 Tunnel",
                detail: "远程管理 Tunnel 已创建（token 不记录）",
                reversible: false
            )
            showToast("Tunnel 已创建")
            await load()
        } catch {
            errorMessage = "新建 Tunnel 失败：\(error.localizedDescription)"
        }
    }

    func deleteTunnel(_ tunnel: CFJSONValue) async {
        guard let id = tunnel.str("id"), !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await api.deleteTunnel(accountID: accountID, tunnelID: id)
            api.recordHistory(
                kind: "tunnel",
                title: "删除 Tunnel",
                detail: "Tunnel 已删除（不可恢复）",
                reversible: false
            )
            showToast("Tunnel 已删除")
            await load()
        } catch {
            errorMessage = "删除 Tunnel 失败：\(error.localizedDescription)"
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

struct ZeroTrustView: View {
    @StateObject private var vm: ZeroTrustViewModel
    @State private var showCreateTunnel = false
    @State private var deletingTunnel: CFJSONValue?
    @State private var deleteConfirmText = ""

    init(api: CloudflareAPI, accountID: String) {
        _vm = StateObject(wrappedValue: ZeroTrustViewModel(api: api, accountID: accountID))
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )
    }

    var body: some View {
        List {
            Section(header: Text("Zero Trust 概览")) {
                Batch4InfoLine(
                    title: "组织",
                    value: vm.organization?.str("name")
                        ?? vm.organization?.str("auth_domain")
                        ?? "未读取"
                )
                Batch4InfoLine(title: "Tunnel 在线", value: "\(vm.onlineTunnelCount) / \(vm.tunnels.count)")
                Batch4InfoLine(title: "Access 应用", value: "\(vm.apps.count)")
                Batch4InfoLine(
                    title: "可复用策略",
                    value: vm.reusablePolicyCount.map { "\($0)" } ?? "读取失败"
                )
                Batch4InfoLine(
                    title: "Gateway 规则",
                    value: vm.gatewayRuleCount.map { "\($0)" } ?? "读取失败"
                )
                Batch4InfoLine(
                    title: "Gateway 列表",
                    value: vm.gatewayListCount.map { "\($0)" } ?? "读取失败"
                )
                Batch4InfoLine(
                    title: "注册设备",
                    value: vm.deviceCount.map { "\($0)" } ?? "读取失败"
                )
                ForEach(Array(vm.overviewErrors.enumerated()), id: \.offset) { _, error in
                    Batch4ErrorText(message: error)
                }
            }

            Section(header: Text("Cloudflare Tunnel（\(vm.tunnels.count)）")) {
                if let error = vm.tunnelsError {
                    Batch4ErrorText(message: error)
                }
                if vm.tunnels.isEmpty && vm.tunnelsError == nil {
                    Text("暂无 Tunnel").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.tunnels.map { CFGenericItem(raw: $0) }) { item in
                    NavigationLink(destination: TunnelDetailView(
                        api: vm.api,
                        accountID: vm.accountID,
                        tunnel: item.raw
                    )) {
                        HStack(spacing: 10) {
                            Image(systemName: "network")
                                .foregroundColor(tunnelColor(item.raw))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.raw.str("name") ?? "未命名 Tunnel")
                                    .font(.subheadline.weight(.medium))
                                Text(tunnelSubtitle(item.raw))
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            StatusPill(
                                text: item.raw.str("status") ?? "未知",
                                color: tunnelColor(item.raw)
                            )
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            deletingTunnel = item.raw
                            deleteConfirmText = ""
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
                Button {
                    showCreateTunnel = true
                } label: {
                    Label("新建远程管理 Tunnel", systemImage: "plus")
                }
            }

            Section(header: Text("Access 应用（\(vm.apps.count)）")) {
                if let error = vm.appsError {
                    Batch4ErrorText(message: error)
                }
                if vm.apps.isEmpty && vm.appsError == nil {
                    Text("暂无 Access 应用").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.apps.map { CFGenericItem(raw: $0) }) { item in
                    NavigationLink(destination: AccessAppDetailView(
                        api: vm.api,
                        accountID: vm.accountID,
                        app: item.raw
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.raw.str("name") ?? "未命名应用")
                                .font(.subheadline.weight(.medium))
                            Text(accessSubtitle(item.raw))
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .lineLimit(2)
                        }
                    }
                }
            }

            if vm.isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .navigationTitle("Tunnel / Zero Trust")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .refreshable { await vm.load() }
        .task { await vm.load() }
        .cfToast(vm.toast)
        .alert("操作失败", isPresented: errorBinding) {
            Button("好", role: .cancel) {}
        } message: {
            Text(vm.errorMessage ?? "")
        }
        .sheet(isPresented: $showCreateTunnel) {
            TunnelCreateView { name in
                Task { await vm.createTunnel(name: name) }
            }
        }
        .sheet(item: Binding(
            get: { vm.createdTunnelToken.map { SecretItem(value: $0) } },
            set: { if $0 == nil { vm.createdTunnelToken = nil } }
        )) { item in
            Batch4SecretView(
                title: "Tunnel Token",
                secret: item.value,
                note: "这是 cloudflared 连接此 Tunnel 的令牌，只显示这一次。不要发给别人；丢失可在 Cloudflare 控制台刷新。"
            )
        }
        .sheet(item: Binding(
            get: { deletingTunnel.map { CFGenericItem(raw: $0) } },
            set: { deletingTunnel = $0?.raw }
        )) { item in
            TunnelDeleteConfirmView(tunnel: item.raw) {
                Task { await vm.deleteTunnel(item.raw) }
            }
        }
        .onAppear {
            RemoteLog.shared.log(event: "page_view", detail: "zero_trust")
        }
    }

    private func tunnelColor(_ tunnel: CFJSONValue) -> Color {
        switch (tunnel.str("status") ?? "").lowercased() {
        case "healthy": return .green
        case "degraded": return .orange
        case "down": return .red
        default: return .gray
        }
    }

    private func tunnelSubtitle(_ tunnel: CFJSONValue) -> String {
        var parts: [String] = []
        if let source = tunnel.str("config_src") { parts.append("配置来源 \(source)") }
        if let created = tunnel.str("created_at") { parts.append("创建 \(Batch4Format.datePrefix(created))") }
        let connections = tunnel.list("connections").count
        if connections > 0 { parts.append("连接 \(connections)") }
        return parts.joined(separator: " · ")
    }

    private func accessSubtitle(_ app: CFJSONValue) -> String {
        var parts: [String] = []
        if let domain = app.str("domain") { parts.append(domain) }
        if let type = app.str("type") { parts.append(type) }
        if let duration = app.str("session_duration") { parts.append("会话 \(duration)") }
        return parts.joined(separator: " · ")
    }
}

private struct SecretItem: Identifiable {
    let value: String
    var id: String { value }
}

private struct TunnelCreateView: View {
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        NavigationView {
            Form {
                Section {
                    TextField("Tunnel 名称", text: $name)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }
                Section {
                    Text("创建远程管理 Tunnel，配置可在 App 内编辑。创建后会显示一次连接 Token。")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            .navigationTitle("新建 Tunnel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("创建") {
                        onSave(name.trimmingCharacters(in: .whitespacesAndNewlines))
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

private struct TunnelDeleteConfirmView: View {
    let tunnel: CFJSONValue
    let onConfirm: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""

    private var name: String { tunnel.str("name") ?? "" }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Text("将永久删除 Tunnel「\(name)」，其公开主机名和私有路由会立即失效。此操作不可恢复。")
                        .font(.caption).foregroundColor(.red)
                    TextField("输入 Tunnel 名称确认", text: $typed)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }
                Section {
                    Button(role: .destructive) {
                        onConfirm()
                        dismiss()
                    } label: {
                        HStack { Spacer(); Text("永久删除"); Spacer() }
                    }
                    .disabled(typed != name)
                }
            }
            .navigationTitle("删除 Tunnel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }
}


// MARK: - Tunnel 详情

struct TunnelIngressDraft: Identifiable {
    let id = UUID()
    var hostname: String
    var path: String
    var service: String
    var raw: CFJSONValue

    init(raw: CFJSONValue) {
        self.raw = raw
        hostname = raw.str("hostname") ?? ""
        path = raw.str("path") ?? ""
        service = raw.str("service") ?? ""
    }

    init(hostname: String = "", path: String = "", service: String = "http://localhost:8080") {
        self.hostname = hostname
        self.path = path
        self.service = service
        raw = .object([:])
    }

    var isCatchAll: Bool { hostname.trimmingCharacters(in: .whitespaces).isEmpty }

    func makeJSON() -> CFJSONValue {
        var object = raw.obj
        if isCatchAll {
            object.removeValue(forKey: "hostname")
            object.removeValue(forKey: "path")
        } else {
            object["hostname"] = .string(hostname.trimmingCharacters(in: .whitespacesAndNewlines))
            let trimmedPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedPath.isEmpty {
                object.removeValue(forKey: "path")
            } else {
                object["path"] = .string(trimmedPath)
            }
        }
        object["service"] = .string(service.trimmingCharacters(in: .whitespacesAndNewlines))
        return .object(object)
    }

    var line: String {
        isCatchAll
            ? "兜底 → \(service)"
            : "\(hostname)\(path) → \(service)"
    }
}

@MainActor
final class TunnelDetailViewModel: ObservableObject {
    @Published var connections: [CFJSONValue] = []
    @Published var connectionsError: String?
    @Published var configuration: CFJSONValue?
    @Published var configError: String?
    @Published var ingress: [TunnelIngressDraft] = []
    @Published var routes: [CFJSONValue] = []
    @Published var routesError: String?
    @Published var isLoading = false
    @Published var isWorking = false
    @Published var errorMessage: String?
    @Published var toast: String?

    let api: CloudflareAPI
    let accountID: String
    let tunnel: CFJSONValue

    init(api: CloudflareAPI, accountID: String, tunnel: CFJSONValue) {
        self.api = api
        self.accountID = accountID
        self.tunnel = tunnel
    }

    var tunnelID: String { tunnel.str("id") ?? "" }
    var tunnelName: String { tunnel.str("name") ?? "Tunnel" }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            connections = try await api.fetchTunnelConnections(
                accountID: accountID, tunnelID: tunnelID
            )
            connectionsError = nil
        } catch {
            connections = tunnel.list("connections")
            connectionsError = connections.isEmpty
                ? "连接器读取失败：\(error.localizedDescription)"
                : nil
        }
        do {
            configuration = try await api.fetchTunnelConfiguration(
                accountID: accountID, tunnelID: tunnelID
            )
            let config = configuration?.child("config") ?? .object([:])
            ingress = config.list("ingress").map { TunnelIngressDraft(raw: $0) }
            configError = nil
        } catch {
            configuration = nil
            ingress = []
            configError = "配置读取失败（本地管理 Tunnel 无法远程编辑）：\(error.localizedDescription)"
        }
        do {
            let allRoutes = try await api.fetchTunnelRoutes(accountID: accountID)
            routes = allRoutes.filter { $0.str("tunnel_id") == tunnelID }
            routesError = nil
        } catch {
            routes = []
            routesError = "私有路由读取失败：\(error.localizedDescription)"
        }
    }

    func saveIngress(_ drafts: [TunnelIngressDraft]) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        let originalConfig = configuration?.child("config") ?? .object([:])
        var config = originalConfig.obj
        config["ingress"] = .array(drafts.map { $0.makeJSON() })
        do {
            _ = try await api.updateTunnelConfiguration(
                accountID: accountID,
                tunnelID: tunnelID,
                config: .object(config)
            )
            api.recordHistory(
                kind: "tunnel_config",
                title: "修改 Tunnel 公开主机名",
                detail: "原配置备份：\(originalConfig.prettyJSON)",
                reversible: false
            )
            showToast("Tunnel 配置已保存")
            await load()
        } catch {
            errorMessage = "保存 Tunnel 配置失败：\(error.localizedDescription)"
        }
    }

    func addRoute(network: String, comment: String) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            _ = try await api.createTunnelRoute(
                accountID: accountID,
                network: network,
                tunnelID: tunnelID,
                comment: comment
            )
            api.recordHistory(
                kind: "tunnel_route",
                title: "添加 Tunnel 私有路由",
                detail: "网段已添加（详情见 Zero Trust 页）",
                reversible: false
            )
            showToast("私有路由已添加")
            await load()
        } catch {
            errorMessage = "添加私有路由失败：\(error.localizedDescription)"
        }
    }

    func deleteRoute(_ route: CFJSONValue) async {
        guard let id = route.str("id"), !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await api.deleteTunnelRoute(accountID: accountID, routeID: id)
            showToast("私有路由已删除")
            await load()
        } catch {
            errorMessage = "删除私有路由失败：\(error.localizedDescription)"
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

struct TunnelDetailView: View {
    @StateObject private var vm: TunnelDetailViewModel
    @State private var showIngressEditor = false
    @State private var showAddRoute = false
    @State private var deletingRoute: CFJSONValue?

    init(api: CloudflareAPI, accountID: String, tunnel: CFJSONValue) {
        _vm = StateObject(wrappedValue: TunnelDetailViewModel(
            api: api, accountID: accountID, tunnel: tunnel
        ))
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )
    }

    var body: some View {
        List {
            Section(header: Text("Tunnel")) {
                Batch4InfoLine(title: "名称", value: vm.tunnelName)
                Batch4InfoLine(title: "状态", value: vm.tunnel.str("status") ?? "未知")
                Batch4InfoLine(title: "配置来源", value: vm.tunnel.str("config_src") ?? "未知")
                Batch4InfoLine(title: "创建时间", value: Batch4Format.datePrefix(vm.tunnel.str("created_at")))
                Batch4InfoLine(title: "Tunnel ID", value: vm.tunnelID)
            }

            Section(header: Text("连接器（\(vm.connections.count)）")) {
                if let error = vm.connectionsError {
                    Batch4ErrorText(message: error)
                }
                if vm.connections.isEmpty && vm.connectionsError == nil {
                    Text("当前没有连接器在线").font(.caption).foregroundColor(.orange)
                }
                ForEach(vm.connections.map { CFGenericItem(raw: $0) }) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.raw.str("colo_name") ?? item.raw.str("id") ?? "连接器")
                            .font(.subheadline.weight(.medium))
                        Text(connectionSubtitle(item.raw))
                            .font(.caption2).foregroundColor(.secondary)
                    }
                }
            }

            Section(header: Text("公开主机名 / Ingress（\(vm.ingress.count)）")) {
                if let error = vm.configError {
                    Batch4ErrorText(message: error)
                }
                ForEach(vm.ingress) { draft in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(draft.isCatchAll ? "兜底规则" : draft.hostname + draft.path)
                            .font(.subheadline.weight(.medium))
                        Text("→ \(draft.service)")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
                Button {
                    showIngressEditor = true
                } label: {
                    Label("编辑公开主机名", systemImage: "pencil")
                }
                .disabled(vm.configuration == nil)
                Text("保存前预览，最后一行必须是无主机名的兜底规则；原配置备份到操作历史。DNS 的橙云 CNAME 需指向 Tunnel 地址。")
                    .font(.caption2).foregroundColor(.secondary)
            }

            Section(header: Text("私有网络路由（\(vm.routes.count)）")) {
                if let error = vm.routesError {
                    Batch4ErrorText(message: error)
                }
                if vm.routes.isEmpty && vm.routesError == nil {
                    Text("暂无私有路由").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.routes.map { CFGenericItem(raw: $0) }) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.raw.str("network") ?? "未知网段")
                            .font(.subheadline.weight(.medium))
                        if let comment = item.raw.str("comment"), !comment.isEmpty {
                            Text(comment).font(.caption2).foregroundColor(.secondary)
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            deletingRoute = item.raw
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
                Button {
                    showAddRoute = true
                } label: {
                    Label("添加私有路由", systemImage: "plus")
                }
            }

            if vm.isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .navigationTitle(vm.tunnelName)
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .refreshable { await vm.load() }
        .task { await vm.load() }
        .cfToast(vm.toast)
        .alert("操作失败", isPresented: errorBinding) {
            Button("好", role: .cancel) {}
        } message: {
            Text(vm.errorMessage ?? "")
        }
        .alert("删除私有路由", isPresented: Binding(
            get: { deletingRoute != nil },
            set: { if !$0 { deletingRoute = nil } }
        )) {
            Button("取消", role: .cancel) { deletingRoute = nil }
            Button("删除", role: .destructive) {
                if let route = deletingRoute {
                    Task { await vm.deleteRoute(route) }
                }
                deletingRoute = nil
            }
        } message: {
            Text("删除后，该网段将不能经此 Tunnel 访问。")
        }
        .sheet(isPresented: $showIngressEditor) {
            TunnelIngressEditorView(initial: vm.ingress) { drafts in
                Task { await vm.saveIngress(drafts) }
            }
        }
        .sheet(isPresented: $showAddRoute) {
            TunnelRouteCreateView { network, comment in
                Task { await vm.addRoute(network: network, comment: comment) }
            }
        }
    }

    private func connectionSubtitle(_ connection: CFJSONValue) -> String {
        var parts: [String] = []
        if let version = connection.str("client_version") { parts.append("cloudflared \(version)") }
        if let opened = connection.str("opened_at") { parts.append("连接于 \(Batch4Format.datePrefix(opened))") }
        if let ip = connection.str("origin_ip") { parts.append(ip) }
        return parts.joined(separator: " · ")
    }
}

private struct TunnelIngressEditorView: View {
    let onSave: ([TunnelIngressDraft]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var drafts: [TunnelIngressDraft]
    @State private var showPreview = false

    init(initial: [TunnelIngressDraft], onSave: @escaping ([TunnelIngressDraft]) -> Void) {
        self.onSave = onSave
        _drafts = State(initialValue: initial.isEmpty
            ? [TunnelIngressDraft(service: "http_status:404")]
            : initial)
    }

    private var isValid: Bool {
        guard let last = drafts.last, last.isCatchAll else { return false }
        return drafts.allSatisfy { !$0.service.trimmingCharacters(in: .whitespaces).isEmpty }
            && drafts.dropLast().allSatisfy { !$0.isCatchAll }
    }

    var body: some View {
        NavigationView {
            Form {
                ForEach(Array(drafts.enumerated()), id: \.element.id) { index, _ in
                    Section(header: Text(index == drafts.count - 1 ? "兜底规则（最后一行）" : "规则 \(index + 1)")) {
                        if index < drafts.count - 1 {
                            TextField("公开主机名，如 app.example.com", text: $drafts[index].hostname)
                                .autocapitalization(.none).disableAutocorrection(true)
                            TextField("路径（可空，如 /api/*）", text: $drafts[index].path)
                                .autocapitalization(.none).disableAutocorrection(true)
                        }
                        TextField("源站服务，如 http://localhost:8080", text: $drafts[index].service)
                            .autocapitalization(.none).disableAutocorrection(true)
                        HStack(spacing: 18) {
                            Button("上移") { move(index, by: -1) }
                                .disabled(index == 0 || index == drafts.count - 1)
                            Button("下移") { move(index, by: 1) }
                                .disabled(index >= drafts.count - 2)
                            Spacer()
                            if index < drafts.count - 1 {
                                Button(role: .destructive) {
                                    drafts.remove(at: index)
                                } label: {
                                    Text("删除")
                                }
                            }
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
                Section {
                    Button {
                        drafts.insert(TunnelIngressDraft(), at: max(0, drafts.count - 1))
                    } label: {
                        Label("添加公开主机名", systemImage: "plus")
                    }
                    Text("规则从上到下匹配。最后一行保持无主机名兜底，常用 http_status:404。")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            .navigationTitle("编辑公开主机名")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("预览保存") { showPreview = true }
                        .disabled(!isValid)
                }
            }
            .sheet(isPresented: $showPreview) {
                Batch4ConfirmView(
                    title: "确认保存 Tunnel 配置",
                    lines: drafts.map { $0.line }
                        + ["整份 ingress 将替换现有配置；原配置备份到操作历史。"],
                    confirmTitle: "保存配置",
                    destructive: false
                ) {
                    onSave(drafts)
                    dismiss()
                }
            }
        }
    }

    private func move(_ index: Int, by offset: Int) {
        let target = index + offset
        guard drafts.indices.contains(index), drafts.indices.contains(target),
              target < drafts.count - 1 else { return }
        drafts.swapAt(index, target)
    }
}

private struct TunnelRouteCreateView: View {
    let onSave: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var network = ""
    @State private var comment = ""

    var body: some View {
        NavigationView {
            Form {
                Section {
                    TextField("网段 CIDR，如 192.168.1.0/24", text: $network)
                        .autocapitalization(.none).disableAutocorrection(true)
                    TextField("备注（可空）", text: $comment)
                }
            }
            .navigationTitle("添加私有路由")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("添加") {
                        onSave(
                            network.trimmingCharacters(in: .whitespacesAndNewlines),
                            comment.trimmingCharacters(in: .whitespacesAndNewlines)
                        )
                        dismiss()
                    }
                    .disabled(!network.contains("/"))
                }
            }
        }
    }
}

// MARK: - Access 应用详情与策略

@MainActor
final class AccessAppDetailViewModel: ObservableObject {
    @Published var appDetail: CFJSONValue?
    @Published var policies: [CFJSONValue] = []
    @Published var isLoading = false
    @Published var isWorking = false
    @Published var errorMessage: String?
    @Published var toast: String?

    let api: CloudflareAPI
    let accountID: String
    let app: CFJSONValue

    init(api: CloudflareAPI, accountID: String, app: CFJSONValue) {
        self.api = api
        self.accountID = accountID
        self.app = app
    }

    var appID: String { app.str("id") ?? "" }
    var displayApp: CFJSONValue { appDetail ?? app }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            appDetail = try await api.fetchAccessApp(accountID: accountID, appID: appID)
        } catch {
            appDetail = nil
        }
        do {
            policies = try await api.fetchAccessPolicies(accountID: accountID, appID: appID)
            errorMessage = nil
        } catch {
            policies = []
            errorMessage = "策略读取失败（需要 Access: Policies:Read）：\(error.localizedDescription)"
        }
    }

    func savePolicy(existing: CFJSONValue?, body: CFJSONValue) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            if let existing = existing, let id = existing.str("id") {
                _ = try await api.updateAccessPolicy(
                    accountID: accountID, appID: appID, policyID: id, body: body
                )
            } else {
                _ = try await api.createAccessPolicy(
                    accountID: accountID, appID: appID, body: body
                )
            }
            api.recordHistory(
                kind: "access_policy",
                title: existing == nil ? "新建 Access 策略" : "修改 Access 策略",
                detail: "策略已保存并回读（不记录邮箱）",
                reversible: false
            )
            showToast("策略已保存")
            await load()
        } catch {
            errorMessage = "保存策略失败：\(error.localizedDescription)"
        }
    }

    func deletePolicy(_ policy: CFJSONValue) async {
        guard let id = policy.str("id"), !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await api.deleteAccessPolicy(accountID: accountID, appID: appID, policyID: id)
            showToast("策略已删除")
            await load()
        } catch {
            errorMessage = "删除策略失败：\(error.localizedDescription)"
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

struct AccessAppDetailView: View {
    @StateObject private var vm: AccessAppDetailViewModel
    @State private var showNewPolicy = false
    @State private var editingPolicy: CFJSONValue?
    @State private var deletingPolicy: CFJSONValue?

    init(api: CloudflareAPI, accountID: String, app: CFJSONValue) {
        _vm = StateObject(wrappedValue: AccessAppDetailViewModel(
            api: api, accountID: accountID, app: app
        ))
    }

    var body: some View {
        List {
            Section(header: Text("应用")) {
                Batch4InfoLine(title: "名称", value: vm.displayApp.str("name") ?? "未命名")
                Batch4InfoLine(title: "域名", value: vm.displayApp.str("domain") ?? "—")
                Batch4InfoLine(title: "类型", value: vm.displayApp.str("type") ?? "—")
                Batch4InfoLine(title: "会话时长", value: vm.displayApp.str("session_duration") ?? "—")
                Batch4InfoLine(
                    title: "自动跳转 IdP",
                    value: vm.displayApp.bool("auto_redirect_to_identity") == true ? "是" : "否/未知"
                )
            }
            Section(header: Text("策略（\(vm.policies.count)）")) {
                if vm.policies.isEmpty && !vm.isLoading {
                    Text("暂无策略或缺少读取权限").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.policies.map { CFGenericItem(raw: $0) }) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(item.raw.str("name") ?? "未命名策略")
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            StatusPill(
                                text: item.raw.str("decision") ?? "未知",
                                color: policyColor(item.raw.str("decision"))
                            )
                        }
                        Text(policySummary(item.raw))
                            .font(.caption).foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 18) {
                            Button("编辑") { editingPolicy = item.raw }
                            Button(role: .destructive) {
                                deletingPolicy = item.raw
                            } label: {
                                Text("删除")
                            }
                        }
                        .font(.caption.weight(.semibold))
                    }
                    .padding(.vertical, 2)
                }
                Button {
                    showNewPolicy = true
                } label: {
                    Label("新建策略", systemImage: "plus")
                }
            }
            if vm.isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .navigationTitle(vm.displayApp.str("name") ?? "Access 应用")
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
        .alert("删除 Access 策略", isPresented: Binding(
            get: { deletingPolicy != nil },
            set: { if !$0 { deletingPolicy = nil } }
        )) {
            Button("取消", role: .cancel) { deletingPolicy = nil }
            Button("删除", role: .destructive) {
                if let policy = deletingPolicy {
                    Task { await vm.deletePolicy(policy) }
                }
                deletingPolicy = nil
            }
        } message: {
            Text("删除后，符合该策略的用户将按其余策略判定，可能无法访问或被放行，请确认。")
        }
        .sheet(isPresented: $showNewPolicy) {
            AccessPolicyEditorView(existing: nil) { body in
                Task { await vm.savePolicy(existing: nil, body: body) }
            }
        }
        .sheet(item: Binding(
            get: { editingPolicy.map { CFGenericItem(raw: $0) } },
            set: { editingPolicy = $0?.raw }
        )) { item in
            AccessPolicyEditorView(existing: item.raw) { body in
                Task { await vm.savePolicy(existing: item.raw, body: body) }
            }
        }
    }

    private func policyColor(_ decision: String?) -> Color {
        switch decision {
        case "allow": return .green
        case "deny": return .red
        case "bypass": return .orange
        default: return .gray
        }
    }

    private func policySummary(_ policy: CFJSONValue) -> String {
        let precedence = policy.num("precedence").map { "优先级 \(Int($0))" } ?? ""
        let include = policy.list("include").map { rule -> String in
            if rule.child("everyone") != nil { return "所有人" }
            if let email = rule.child("email")?.str("email") { return email }
            if let domain = rule.child("email_domain")?.str("domain") { return "@\(domain)" }
            if rule.child("any_valid_service_token") != nil { return "有效服务令牌" }
            return rule.obj.keys.first ?? "规则"
        }
        return [precedence, include.joined(separator: ", ")]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

private struct AccessPolicyEditorView: View {
    let existing: CFJSONValue?
    let onSave: (CFJSONValue) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var decision = "allow"
    @State private var precedence = "1"
    @State private var includeKind = "email"
    @State private var includeValue = ""
    @State private var includeJSON = "[]"
    @State private var excludeJSON = "[]"
    @State private var requireJSON = "[]"
    @State private var sessionDuration = ""

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("策略")) {
                    TextField("策略名", text: $name)
                    Picker("决定", selection: $decision) {
                        Text("允许 allow").tag("allow")
                        Text("拒绝 deny").tag("deny")
                        Text("绕过 bypass").tag("bypass")
                        Text("服务令牌 non_identity").tag("non_identity")
                    }
                    TextField("优先级 precedence", text: $precedence)
                        .keyboardType(.numberPad)
                    TextField("会话时长（可空，如 24h）", text: $sessionDuration)
                        .autocapitalization(.none).disableAutocorrection(true)
                }
                Section(header: Text("包含条件（include）")) {
                    Picker("快速类型", selection: $includeKind) {
                        Text("指定邮箱").tag("email")
                        Text("邮箱域名").tag("email_domain")
                        Text("所有人").tag("everyone")
                        Text("有效服务令牌").tag("service_token")
                        Text("自定义 JSON").tag("custom")
                    }
                    if includeKind == "email" || includeKind == "email_domain" {
                        TextField(
                            includeKind == "email" ? "邮箱地址" : "域名，如 example.com",
                            text: $includeValue
                        )
                        .keyboardType(.emailAddress)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    }
                    if includeKind == "custom" {
                        Batch4JSONEditor(title: "include JSON 数组", text: $includeJSON)
                    }
                    Text("编辑已有复杂策略时默认保留原 include JSON；切换快速类型会覆盖。")
                        .font(.caption2).foregroundColor(.secondary)
                }
                Section(header: Text("高级（JSON 数组，可留 []）")) {
                    Batch4JSONEditor(title: "exclude", text: $excludeJSON, minHeight: 70)
                    Batch4JSONEditor(title: "require", text: $requireJSON, minHeight: 70)
                }
            }
            .navigationTitle(existing == nil ? "新建 Access 策略" : "编辑 Access 策略")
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
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        if includeKind == "email" { return includeValue.contains("@") }
        if includeKind == "email_domain" { return includeValue.contains(".") }
        if includeKind == "custom" {
            return CFJSONValue.parseJSON(includeJSON)?.arrayValue != nil
        }
        return CFJSONValue.parseJSON(excludeJSON)?.arrayValue != nil
            && CFJSONValue.parseJSON(requireJSON)?.arrayValue != nil
    }

    private func populate() {
        guard let existing = existing else { return }
        name = existing.str("name") ?? ""
        decision = existing.str("decision") ?? "allow"
        precedence = existing.num("precedence").map { String(Int($0)) } ?? "1"
        sessionDuration = existing.str("session_duration") ?? ""
        includeKind = "custom"
        includeJSON = CFJSONValue.array(existing.list("include")).prettyJSON
        excludeJSON = CFJSONValue.array(existing.list("exclude")).prettyJSON
        requireJSON = CFJSONValue.array(existing.list("require")).prettyJSON
    }

    private func makeBody() -> CFJSONValue? {
        var body = existing?.strippingReadOnlyKeys().obj ?? [:]
        body["name"] = .string(name.trimmingCharacters(in: .whitespacesAndNewlines))
        body["decision"] = .string(decision)
        body["precedence"] = .number(Double(Int(precedence) ?? 1))
        let include: CFJSONValue
        switch includeKind {
        case "everyone":
            include = .array([.object(["everyone": .object([:])])])
        case "service_token":
            include = .array([.object(["any_valid_service_token": .object([:])])])
        case "email_domain":
            include = .array([
                .object([
                    "email_domain": .object([
                        "domain": .string(includeValue.trimmingCharacters(in: .whitespacesAndNewlines))
                    ])
                ])
            ])
        case "custom":
            guard let parsed = CFJSONValue.parseJSON(includeJSON), parsed.arrayValue != nil else {
                return nil
            }
            include = parsed
        default:
            include = .array([
                .object([
                    "email": .object([
                        "email": .string(includeValue.trimmingCharacters(in: .whitespacesAndNewlines))
                    ])
                ])
            ])
        }
        body["include"] = include
        if let exclude = CFJSONValue.parseJSON(excludeJSON), exclude.arrayValue != nil {
            body["exclude"] = exclude
        }
        if let require = CFJSONValue.parseJSON(requireJSON), require.arrayValue != nil {
            body["require"] = require
        }
        let duration = sessionDuration.trimmingCharacters(in: .whitespacesAndNewlines)
        if duration.isEmpty {
            body.removeValue(forKey: "session_duration")
        } else {
            body["session_duration"] = .string(duration)
        }
        return .object(body)
    }
}
