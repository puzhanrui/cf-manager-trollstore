import SwiftUI

// MARK: - 版本与部署

@MainActor
final class WorkerVersionsViewModel: ObservableObject {
    @Published var versions: [CFWorkerVersion] = []
    @Published var deployments: [CFWorkerDeployment] = []
    @Published var isLoading = false
    @Published var isRollingBack = false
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

    var currentVersionIDs: Set<String> {
        Set((deployments.first?.versions ?? []).compactMap { $0.versionID })
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            versions = try await api.fetchWorkerVersions(accountID: accountID, scriptName: scriptName)
        } catch {
            errorMessage = "版本读取失败：\(error.localizedDescription)"
        }
        do {
            deployments = try await api.fetchWorkerDeployments(accountID: accountID, scriptName: scriptName)
        } catch {
            let message = "部署记录读取失败：\(error.localizedDescription)"
            errorMessage = errorMessage.map { "\($0)\n\(message)" } ?? message
        }
    }

    func rollback(to version: CFWorkerVersion) async {
        guard let versionID = version.versionID else {
            errorMessage = "接口未返回版本 ID，无法回滚"
            return
        }
        isRollingBack = true
        errorMessage = nil
        defer { isRollingBack = false }
        do {
            try await api.rollbackWorker(
                accountID: accountID,
                scriptName: scriptName,
                versionID: versionID
            )
            await load()
            guard currentVersionIDs.contains(versionID) else {
                throw CFServiceError.cloudflare(["回滚请求已提交，但回读当前部署未确认到目标版本，请刷新查看"])
            }
            api.recordHistory(
                kind: "worker_rollback",
                title: "回滚 Worker",
                detail: "Worker「\(scriptName)」已回滚到\(version.numberText)。",
                reversible: false
            )
            RemoteLog.shared.log(event: "worker_rollback_succeeded")
            showToast("已回滚到\(version.numberText)")
        } catch {
            errorMessage = error.localizedDescription
            RemoteLog.shared.log(event: "worker_rollback_failed", level: "error")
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

struct WorkerVersionsView: View {
    @StateObject private var vm: WorkerVersionsViewModel
    @State private var rollbackTarget: CFWorkerVersion?

    init(api: CloudflareAPI, accountID: String, scriptName: String) {
        _vm = StateObject(wrappedValue: WorkerVersionsViewModel(
            api: api, accountID: accountID, scriptName: scriptName
        ))
    }

    var body: some View {
        List {
            if let error = vm.errorMessage {
                Section { Text(error).font(.caption).foregroundColor(.red) }
            }

            Section(header: Text("当前部署")) {
                if let current = vm.deployments.first {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(shortDate(current.createdOn))
                            .font(.subheadline.weight(.semibold))
                        Text(deploymentSummary(current))
                            .font(.caption).foregroundColor(.secondary)
                        if let message = current.annotations?.message {
                            Text(message).font(.caption2).foregroundColor(.secondary)
                        }
                    }
                } else if !vm.isLoading {
                    Text("暂无部署记录").font(.caption).foregroundColor(.secondary)
                }
            }

            Section(
                header: Text("版本（\(vm.versions.count)）"),
                footer: Text("回滚会立即创建新部署，让所选版本接管 100% 流量；Secrets 变更等情况可能被 Cloudflare 阻止，失败原因会原样显示。")
            ) {
                if vm.versions.isEmpty && !vm.isLoading {
                    Text("暂无版本记录").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.versions) { version in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(version.numberText)
                                    .font(.subheadline.weight(.semibold))
                                if let versionID = version.versionID,
                                   vm.currentVersionIDs.contains(versionID) {
                                    StatusPill(text: "当前", color: .green)
                                }
                            }
                            Text("\(shortDate(version.metadata?.createdOn)) · \(version.metadata?.source ?? "未知来源")")
                                .font(.caption).foregroundColor(.secondary)
                            Text(version.versionID ?? "")
                                .font(.caption2).foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        if let versionID = version.versionID,
                           !vm.currentVersionIDs.contains(versionID) {
                            Button("回滚") {
                                rollbackTarget = version
                            }
                            .buttonStyle(.bordered)
                            .tint(CFTheme.orange)
                            .disabled(vm.isRollingBack)
                        }
                    }
                    .padding(.vertical, 3)
                }
            }

            Section(header: Text("部署记录（\(vm.deployments.count)）")) {
                ForEach(vm.deployments) { deployment in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(shortDate(deployment.createdOn))
                            .font(.subheadline.weight(.medium))
                        Text(deploymentSummary(deployment))
                            .font(.caption).foregroundColor(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }

            if vm.isLoading || vm.isRollingBack {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .navigationTitle("版本与部署")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .refreshable { await vm.load() }
        .task { await vm.load() }
        .alert(item: $rollbackTarget) { version in
            Alert(
                title: Text("回滚到\(version.numberText)？"),
                message: Text("该版本将立即接管 100% 流量。当前版本仍保留在版本列表中，可再切回。"),
                primaryButton: .destructive(Text("回滚")) {
                    Task { await vm.rollback(to: version) }
                },
                secondaryButton: .cancel(Text("取消"))
            )
        }
        .cfToast(vm.toast)
        .onAppear { RemoteLog.shared.log(event: "page_view", detail: "worker_versions") }
    }

    private func deploymentSummary(_ deployment: CFWorkerDeployment) -> String {
        let versions = (deployment.versions ?? []).map { item in
            "\(String((item.versionID ?? "").prefix(8)))… \(Int(item.percentage ?? 0))%"
        }.joined(separator: "，")
        return "\(deployment.source ?? "未知来源") · \(versions.isEmpty ? "未返回版本" : versions)"
    }

    private func shortDate(_ raw: String?) -> String {
        guard let raw = raw, raw.count >= 16 else { return raw ?? "未知时间" }
        return String(raw.prefix(16)).replacingOccurrences(of: "T", with: " ")
    }
}

// MARK: - Tail 日志与指标

@MainActor
final class WorkerLogsViewModel: ObservableObject {
    @Published var lines: [String] = []
    @Published var isTailing = false
    @Published var isStarting = false
    @Published var errorMessage: String?
    @Published var metrics: CFWorkerMetrics?
    @Published var metricsError: String?
    @Published var metricsHours = 24

    let api: CloudflareAPI
    let accountID: String
    let scriptName: String

    private var tail: CFWorkerTail?
    private var socket: URLSessionWebSocketTask?
    private var session: URLSession?

    init(api: CloudflareAPI, accountID: String, scriptName: String) {
        self.api = api
        self.accountID = accountID
        self.scriptName = scriptName
    }

    func loadMetrics() async {
        do {
            metrics = try await api.fetchWorkerMetrics(
                accountID: accountID,
                scriptName: scriptName,
                hours: metricsHours
            )
            metricsError = nil
        } catch {
            metrics = nil
            metricsError = error.localizedDescription
        }
    }

    func startTail() async {
        guard !isTailing, !isStarting else { return }
        isStarting = true
        errorMessage = nil
        defer { isStarting = false }
        do {
            let created = try await api.createWorkerTail(
                accountID: accountID,
                scriptName: scriptName
            )
            guard let urlString = created.url, let url = URL(string: urlString) else {
                throw CFServiceError.cloudflare(["Tail 接口未返回 WebSocket 地址，当前套餐或权限可能不支持实时日志"])
            }
            tail = created
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 30
            let newSession = URLSession(configuration: config)
            session = newSession
            var request = URLRequest(url: url)
            request.setValue("trace-v1", forHTTPHeaderField: "Sec-WebSocket-Protocol")
            let task = newSession.webSocketTask(with: request)
            socket = task
            isTailing = true
            task.resume()
            appendLine("已连接实时日志，等待 Worker 请求…")
            RemoteLog.shared.log(event: "worker_tail_started")
            receiveNext()
        } catch {
            errorMessage = "实时日志启动失败：\(error.localizedDescription)\n需要 Workers Tail Read 或 Workers Scripts Write 权限。"
            RemoteLog.shared.log(event: "worker_tail_failed", level: "error")
        }
    }

    func stopTail() async {
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        session?.finishTasksAndInvalidate()
        session = nil
        let currentTail = tail
        tail = nil
        isTailing = false
        if let tailID = currentTail?.tailID {
            try? await api.deleteWorkerTail(
                accountID: accountID,
                scriptName: scriptName,
                tailID: tailID
            )
        }
        appendLine("已停止实时日志")
        RemoteLog.shared.log(event: "worker_tail_stopped", count: lines.count)
    }

    func clear() {
        lines = []
    }

    private func receiveNext() {
        guard let socket = socket else { return }
        socket.receive { [weak self] result in
            Task { @MainActor in
                guard let self = self, self.isTailing else { return }
                switch result {
                case .success(let message):
                    switch message {
                    case .string(let text):
                        self.appendLine(Self.formatTailEvent(text))
                    case .data(let data):
                        self.appendLine(Self.formatTailEvent(String(data: data, encoding: .utf8) ?? ""))
                    @unknown default:
                        break
                    }
                    self.receiveNext()
                case .failure(let error):
                    self.errorMessage = "实时日志连接中断：\(error.localizedDescription)"
                    self.isTailing = false
                    RemoteLog.shared.log(event: "worker_tail_disconnected", level: "warn")
                }
            }
        }
    }

    private func appendLine(_ line: String) {
        let trimmed = String(line.prefix(4000))
        guard !trimmed.isEmpty else { return }
        lines.append(trimmed)
        if lines.count > 200 {
            lines = Array(lines.suffix(200))
        }
    }

    private static func formatTailEvent(_ raw: String) -> String {
        guard let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let pretty = try? JSONSerialization.data(
                withJSONObject: object,
                options: [.prettyPrinted, .sortedKeys]
              ),
              let text = String(data: pretty, encoding: .utf8) else {
            return raw
        }
        return text
    }
}

struct WorkerLogsView: View {
    @StateObject private var vm: WorkerLogsViewModel

    init(api: CloudflareAPI, accountID: String, scriptName: String) {
        _vm = StateObject(wrappedValue: WorkerLogsViewModel(
            api: api, accountID: accountID, scriptName: scriptName
        ))
    }

    var body: some View {
        List {
            Section(header: Text("调用指标")) {
                Picker("时间范围", selection: $vm.metricsHours) {
                    Text("近 24 小时").tag(24)
                    Text("近 7 天").tag(168)
                }
                .pickerStyle(.segmented)
                .onChange(of: vm.metricsHours) { _ in
                    Task { await vm.loadMetrics() }
                }
                if let metrics = vm.metrics {
                    metricRow("请求", "\(Int(metrics.requests))")
                    metricRow("错误", "\(Int(metrics.errors))（\(metrics.errorRateText)）")
                    metricRow("子请求", "\(Int(metrics.subrequests))")
                    metricRow("CPU P50 / P99", "\(formatMs(metrics.cpuP50)) / \(formatMs(metrics.cpuP99))")
                    metricRow("Wall P50 / P99", "\(formatMs(metrics.wallP50)) / \(formatMs(metrics.wallP99))")
                } else if let error = vm.metricsError {
                    Text("指标不可用：\(error)\n需要 Account Analytics:Read 权限；无数据时 Cloudflare 也可能返回空。")
                        .font(.caption).foregroundColor(.orange)
                } else {
                    HStack { Spacer(); ProgressView(); Spacer() }
                }
            }

            Section(
                header: Text("实时日志（Tail）"),
                footer: Text("日志内容只显示在本机，不上报远程日志。离开页面会自动停止并删除 Tail 会话。")
            ) {
                HStack(spacing: 12) {
                    Button {
                        Task {
                            if vm.isTailing {
                                await vm.stopTail()
                            } else {
                                await vm.startTail()
                            }
                        }
                    } label: {
                        Label(vm.isTailing ? "停止" : "开始实时日志",
                              systemImage: vm.isTailing ? "stop.circle" : "play.circle")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(vm.isTailing ? .red : CFTheme.orange)
                    .disabled(vm.isStarting)

                    Button("清空") { vm.clear() }
                        .buttonStyle(.bordered)
                    Button("复制") {
                        UIPasteboard.general.string = vm.lines.joined(separator: "\n\n")
                    }
                    .buttonStyle(.bordered)
                    .disabled(vm.lines.isEmpty)
                }
                if vm.isStarting {
                    HStack { Spacer(); ProgressView("正在创建 Tail…"); Spacer() }
                }
                if let error = vm.errorMessage {
                    Text(error).font(.caption).foregroundColor(.red)
                }
                if vm.lines.isEmpty {
                    Text("暂无日志。开始后访问一次 Worker 地址或触发 Cron，这里会显示请求、console.log 和异常。")
                        .font(.caption).foregroundColor(.secondary)
                }
                ForEach(Array(vm.lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .navigationTitle("日志与指标")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .task { await vm.loadMetrics() }
        .onDisappear {
            Task { await vm.stopTail() }
        }
        .onAppear { RemoteLog.shared.log(event: "page_view", detail: "worker_logs") }
    }

    private func metricRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundColor(.secondary)
            Spacer()
            Text(value).font(.subheadline.weight(.medium))
        }
        .font(.caption)
    }

    private func formatMs(_ value: Double?) -> String {
        guard let value = value else { return "—" }
        return String(format: "%.1f ms", value)
    }
}

// MARK: - 在线测试请求

struct WorkerTestView: View {
    let scriptName: String
    let suggestedURL: String

    @State private var method = "GET"
    @State private var urlText = ""
    @State private var headersText = ""
    @State private var bodyText = ""
    @State private var resultText = ""
    @State private var isSending = false

    var body: some View {
        Form {
            Section(header: Text("请求")) {
                Picker("方法", selection: $method) {
                    ForEach(["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD"], id: \.self) { item in
                        Text(item).tag(item)
                    }
                }
                TextField("完整 URL，如 https://api.example.com/health", text: $urlText)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .keyboardType(.URL)
                Text("请求头，每行 Name: Value").font(.caption).foregroundColor(.secondary)
                TextEditor(text: $headersText)
                    .frame(minHeight: 64)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                if method != "GET" && method != "HEAD" {
                    Text("请求体").font(.caption).foregroundColor(.secondary)
                    TextEditor(text: $bodyText)
                        .frame(minHeight: 80)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }
                Button {
                    Task { await send() }
                } label: {
                    HStack {
                        Spacer()
                        if isSending { ProgressView() }
                        Label("发送测试请求", systemImage: "paperplane")
                        Spacer()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(CFTheme.orange)
                .disabled(isSending || urlText.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            Section(
                header: Text("结果"),
                footer: Text("测试 URL、请求头和响应内容只显示在本机，不上报远程日志；远程日志只记状态码和耗时。")
            ) {
                if resultText.isEmpty {
                    Text("尚未发送").font(.caption).foregroundColor(.secondary)
                } else {
                    Text(resultText)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("复制结果") {
                        UIPasteboard.general.string = resultText
                    }
                }
            }
        }
        .navigationTitle("在线测试")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .onAppear {
            if urlText.isEmpty { urlText = suggestedURL }
            RemoteLog.shared.log(event: "page_view", detail: "worker_test")
        }
    }

    private func send() async {
        let trimmed = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else {
            resultText = "URL 无效，请输入 http:// 或 https:// 开头的完整地址。"
            return
        }
        isSending = true
        defer { isSending = false }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        for line in headersText.split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1).map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            if parts.count == 2 {
                request.setValue(parts[1], forHTTPHeaderField: parts[0])
            }
        }
        if method != "GET" && method != "HEAD" && !bodyText.isEmpty {
            request.httpBody = Data(bodyText.utf8)
        }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        let started = Date()
        do {
            let (data, response) = try await session.data(for: request)
            let duration = Int(Date().timeIntervalSince(started) * 1000)
            guard let http = response as? HTTPURLResponse else {
                resultText = "无有效 HTTP 响应，耗时 \(duration) ms"
                return
            }
            let headers = http.allHeaderFields
                .map { "\($0.key): \($0.value)" }
                .sorted()
                .joined(separator: "\n")
            let body = String(data: data.prefix(20000), encoding: .utf8)
                ?? "（响应不是 UTF-8 文本，共 \(data.count) 字节）"
            resultText = """
            HTTP \(http.statusCode) · \(duration) ms · \(data.count) 字节

            \(headers)

            \(body)
            """
            RemoteLog.shared.log(
                event: "worker_test_completed",
                durationMs: duration,
                httpStatus: http.statusCode,
                detail: method
            )
        } catch {
            let duration = Int(Date().timeIntervalSince(started) * 1000)
            resultText = "请求失败（\(duration) ms）：\(error.localizedDescription)"
            RemoteLog.shared.log(
                event: "worker_test_failed",
                level: "error",
                durationMs: duration,
                httpStatus: 0,
                detail: method
            )
        }
    }
}

// MARK: - 新建 Worker

struct WorkerCreateView: View {
    @ObservedObject var vm: WorkersViewModel
    let onCreated: (CFWorkerScript) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var template = "hello"
    @State private var isCreating = false
    @State private var errorMessage: String?

    private var normalizedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var isValidName: Bool {
        normalizedName.count <= 63
            && normalizedName.range(
                of: "^[a-z0-9][a-z0-9-]*$",
                options: .regularExpression
            ) != nil
    }

    private var alreadyExists: Bool {
        vm.workers.contains { $0.id == normalizedName }
    }

    var body: some View {
        NavigationView {
            Form {
                Section(
                    header: Text("Worker 名称"),
                    footer: Text("只能用小写字母、数字和连字符，最长 63 个字符。创建后还没有路由或自定义域名，不会对外提供服务。")
                ) {
                    TextField("如 my-api", text: $name)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    if !name.isEmpty && !isValidName {
                        Text("名称格式不正确").font(.caption).foregroundColor(.red)
                    }
                    if alreadyExists {
                        Text("已有同名 Worker，继续创建会覆盖它的源码").font(.caption).foregroundColor(.orange)
                    }
                }

                Section(header: Text("模板")) {
                    Picker("模板", selection: $template) {
                        Text("Hello World").tag("hello")
                        Text("JSON API").tag("json")
                        Text("Cron 定时任务").tag("cron")
                    }
                    .pickerStyle(.segmented)
                    Text(templateSource)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let error = errorMessage {
                    Section { Text(error).font(.caption).foregroundColor(.red) }
                }
            }
            .navigationTitle("新建 Worker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(alreadyExists ? "覆盖创建" : "创建并部署") {
                        Task { await create() }
                    }
                    .disabled(!isValidName || isCreating)
                }
            }
            .onAppear { RemoteLog.shared.log(event: "page_view", detail: "worker_create") }
        }
    }

    private var templateSource: String {
        switch template {
        case "json":
            return """
            export default {
              async fetch(request, env, ctx) {
                const url = new URL(request.url);
                return Response.json({
                  ok: true,
                  path: url.pathname,
                  method: request.method,
                  time: new Date().toISOString()
                });
              }
            };
            """
        case "cron":
            return """
            export default {
              async fetch(request, env, ctx) {
                return new Response("Cron Worker is running");
              },
              async scheduled(event, env, ctx) {
                console.log("Cron triggered", event.cron, new Date().toISOString());
              }
            };
            """
        default:
            return """
            export default {
              async fetch(request, env, ctx) {
                return new Response("Hello from CF Manager");
              }
            };
            """
        }
    }

    private func create() async {
        guard let accountID = vm.selectedAccountID else {
            errorMessage = "未选择 Cloudflare 账户"
            return
        }
        isCreating = true
        errorMessage = nil
        defer { isCreating = false }
        do {
            try await vm.api.createWorker(
                accountID: accountID,
                scriptName: normalizedName,
                source: templateSource
            )
            if template == "cron" {
                try await vm.api.updateWorkerSchedules(
                    accountID: accountID,
                    scriptName: normalizedName,
                    crons: ["0 * * * *"]
                )
            }
            vm.api.recordHistory(
                kind: "worker_create",
                title: "新建 Worker",
                detail: "已用模板创建 Worker「\(normalizedName)」。尚未绑定路由或自定义域名。",
                reversible: false
            )
            RemoteLog.shared.log(event: "worker_created", detail: template)
            await vm.load()
            let created = vm.workers.first { $0.id == normalizedName } ?? CFWorkerScript(
                id: normalizedName,
                tag: nil,
                createdOn: nil,
                modifiedOn: nil,
                compatibilityDate: nil,
                usageModel: nil,
                handlers: ["fetch"],
                hasModules: true,
                lastDeployedFrom: "cf-manager"
            )
            dismiss()
            onCreated(created)
        } catch {
            errorMessage = error.localizedDescription
            RemoteLog.shared.log(event: "worker_create_failed", level: "error", detail: template)
        }
    }
}
