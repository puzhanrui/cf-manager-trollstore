import SwiftUI

struct HealthZoneItem: Identifiable {
    let zone: CFZone
    var dnsSummary: String = "未读取"
    var dnsError: String?
    var probeSummary: String = "未探活"
    var probeOK: Bool?
    var probeStatus: Int?
    var probeDurationMs: Int?
    var certSummary: String = "未读取"
    var certError: String?
    var certDaysLeft: Int?

    var id: String { zone.id }
    var isAbnormal: Bool {
        zone.paused || zone.status != "active" || probeOK == false
            || dnsError != nil || certError != nil
            || (certDaysLeft != nil && certDaysLeft! < 14)
    }
    var statusText: String {
        if zone.paused { return "已暂停" }
        if zone.status != "active" { return zone.status }
        if probeOK == false { return "探活失败" }
        if certDaysLeft != nil && certDaysLeft! < 14 { return "证书将到期" }
        return "正常"
    }
    var statusColor: Color {
        isAbnormal ? .orange : .green
    }
}

@MainActor
final class HealthOverviewViewModel: ObservableObject {
    @Published var accounts: [CFAccountInfo] = []
    @Published var selectedAccountID: String?
    @Published var zones: [HealthZoneItem] = []
    @Published var workerCount: Int?
    @Published var workerError: String?
    @Published var metrics: CFWorkerMetrics?
    @Published var metricsError: String?
    @Published var kvCount: Int?
    @Published var kvError: String?
    @Published var r2Count: Int?
    @Published var r2Error: String?
    @Published var r2Usage: CFR2Usage?
    @Published var r2UsageError: String?
    @Published var d1Count: Int?
    @Published var d1Error: String?
    @Published var queueCount: Int?
    @Published var queueBacklog: Int?
    @Published var queueError: String?
    @Published var tunnelOnline: Int?
    @Published var tunnelTotal: Int?
    @Published var tunnelError: String?
    @Published var emailEnabledCount: Int?
    @Published var emailCheckedCount: Int = 0
    @Published var registrarSummary: String?
    @Published var registrarError: String?
    @Published var isLoading = false
    @Published var lastChecked: Date?
    @Published var errorMessage: String?

    let api: CloudflareAPI

    init(api: CloudflareAPI) {
        self.api = api
    }

    var selectedAccount: CFAccountInfo? {
        accounts.first { $0.id == selectedAccountID }
    }

    var abnormalCount: Int {
        zones.filter { $0.isAbnormal }.count
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        let started = Date()
        defer { isLoading = false }

        do {
            if accounts.isEmpty {
                accounts = try await api.fetchAccounts()
                if selectedAccountID == nil || !accounts.contains(where: { $0.id == selectedAccountID }) {
                    selectedAccountID = accounts.first?.id
                }
            }
        } catch {
            errorMessage = "账户读取失败：\(error.localizedDescription)"
        }

        var items: [HealthZoneItem] = []
        do {
            let fetchedZones = try await api.fetchZones()
            for zone in fetchedZones {
                items.append(await checkZone(zone))
            }
        } catch {
            errorMessage = "域名读取失败：\(error.localizedDescription)"
        }
        zones = items.sorted {
            if $0.isAbnormal != $1.isAbnormal { return $0.isAbnormal && !$1.isAbnormal }
            return $0.zone.name < $1.zone.name
        }

        var emailEnabled = 0
        var emailChecked = 0
        for item in zones {
            if let settings = try? await api.fetchEmailRoutingSettings(zoneID: item.zone.id) {
                emailChecked += 1
                if settings.bool("enabled") == true {
                    emailEnabled += 1
                }
            }
        }
        emailCheckedCount = emailChecked
        emailEnabledCount = emailChecked > 0 ? emailEnabled : nil

        if let accountID = selectedAccountID {
            do {
                workerCount = try await api.fetchWorkers(accountID: accountID).count
                workerError = nil
            } catch {
                workerCount = nil
                workerError = error.localizedDescription
            }
            do {
                metrics = try await api.fetchWorkerMetrics(accountID: accountID, hours: 24)
                metricsError = nil
            } catch {
                metrics = nil
                metricsError = error.localizedDescription
            }
            do {
                kvCount = try await api.fetchKVNamespaces(accountID: accountID).count
                kvError = nil
            } catch {
                kvCount = nil
                kvError = error.localizedDescription
            }
            do {
                r2Count = try await api.fetchR2Buckets(accountID: accountID).count
                r2Error = nil
            } catch {
                r2Count = nil
                r2Error = error.localizedDescription
            }
            do {
                r2Usage = try await api.fetchR2Usage(accountID: accountID)
                r2UsageError = nil
            } catch {
                r2Usage = nil
                r2UsageError = error.localizedDescription
            }
            do {
                d1Count = try await api.fetchD1Databases(accountID: accountID).count
                d1Error = nil
            } catch {
                d1Count = nil
                d1Error = error.localizedDescription
            }
            do {
                let queues = try await api.fetchQueues(accountID: accountID)
                queueCount = queues.count
                var backlog = 0
                var metricsOK = false
                for queue in queues.prefix(20) {
                    if let queueID = queue.queueID,
                       let metrics = try? await api.fetchQueueMetrics(
                           accountID: accountID,
                           queueID: queueID
                       ) {
                        backlog += Int(metrics.backlogCount ?? 0)
                        metricsOK = true
                    }
                }
                queueBacklog = metricsOK ? backlog : nil
                queueError = nil
            } catch {
                queueCount = nil
                queueBacklog = nil
                queueError = error.localizedDescription
            }
            do {
                let tunnels = try await api.fetchTunnels(accountID: accountID)
                tunnelTotal = tunnels.count
                tunnelOnline = tunnels.filter {
                    ["healthy", "degraded"].contains($0.str("status") ?? "")
                        || !$0.list("connections").isEmpty
                }.count
                tunnelError = nil
            } catch {
                tunnelTotal = nil
                tunnelOnline = nil
                tunnelError = error.localizedDescription
            }
            do {
                let domains = try await api.fetchRegistrarDomains(accountID: accountID)
                if domains.isEmpty {
                    registrarSummary = "账号下没有 Registrar 域名"
                } else {
                    let dated = domains.compactMap { domain -> (String, Date)? in
                        guard let name = domain.str("name"),
                              let raw = domain.str("expires_at") ?? domain.str("expiry_date"),
                              let date = Self.parseDate(raw) else { return nil }
                        return (name, date)
                    }.sorted { $0.1 < $1.1 }
                    if let soonest = dated.first {
                        let days = Calendar.current.dateComponents(
                            [.day], from: Date(), to: soonest.1
                        ).day ?? 0
                        registrarSummary = "共 \(domains.count) 个，最早到期 \(soonest.0) 还剩 \(days) 天"
                    } else {
                        registrarSummary = "共 \(domains.count) 个，接口未返回到期日"
                    }
                }
                registrarError = nil
            } catch {
                registrarSummary = nil
                registrarError = error.localizedDescription
            }
        }

        lastChecked = Date()
        RemoteLog.shared.log(
            event: "health_check_completed",
            level: abnormalCount > 0 ? "warn" : "info",
            durationMs: Int(Date().timeIntervalSince(started) * 1000),
            count: zones.count,
            detail: "abnormal=\(abnormalCount) workers=\(workerCount ?? -1) kv=\(kvCount ?? -1) r2=\(r2Count ?? -1)"
        )
    }

    func switchAccount(_ id: String) async {
        selectedAccountID = id
        await load()
    }

    private func checkZone(_ zone: CFZone) async -> HealthZoneItem {
        var item = HealthZoneItem(zone: zone)
        var probeHost = zone.name
        do {
            let records = try await api.fetchRecords(zoneID: zone.id)
            let rootRecords = records.filter {
                ($0.name == zone.name || $0.name == "@")
                    && ["A", "AAAA", "CNAME"].contains($0.type.uppercased())
            }
            let wwwRecords = records.filter {
                $0.name == "www.\(zone.name)"
                    && ["A", "AAAA", "CNAME"].contains($0.type.uppercased())
            }
            let shown = rootRecords.isEmpty ? wwwRecords : rootRecords
            if !rootRecords.isEmpty {
                probeHost = zone.name
            } else if !wwwRecords.isEmpty {
                probeHost = "www.\(zone.name)"
            }
            if shown.isEmpty {
                item.dnsSummary = "根域/www 没有 A、AAAA 或 CNAME 记录"
            } else {
                item.dnsSummary = shown.prefix(3).map { record in
                    "\(record.type) \(record.content)\(record.proxied == true ? "（橙云）" : "（灰云）")"
                }.joined(separator: "；")
            }
        } catch {
            item.dnsSummary = "DNS 读取失败"
            item.dnsError = error.localizedDescription
        }

        let probe = await Self.probeHTTPS(host: probeHost)
        item.probeOK = probe.ok
        item.probeStatus = probe.status
        item.probeDurationMs = probe.durationMs
        item.probeSummary = probe.summary
        RemoteLog.shared.log(
            event: "health_https_probe",
            level: probe.ok ? "info" : "warn",
            durationMs: probe.durationMs,
            httpStatus: probe.status,
            detail: probe.ok ? "ok" : "failed"
        )

        do {
            async let packsTask = api.fetchCertificatePacks(zoneID: zone.id)
            async let universalTask = api.fetchUniversalSSL(zoneID: zone.id)
            let packs = try await packsTask
            let universal = try await universalTask
            let expiries = packs.flatMap { $0.certificates ?? [] }
                .compactMap { $0.expiresOn }
                .compactMap { Self.parseDate($0) }
            let statuses = packs.compactMap { $0.status }
            var parts: [String] = []
            parts.append("通用 SSL \(universal.enabled == true ? "已开启" : "未开启")")
            if !statuses.isEmpty {
                parts.append("证书包 \(statuses.joined(separator: "/"))")
            }
            if let earliest = expiries.min() {
                let days = Calendar.current.dateComponents([.day], from: Date(), to: earliest).day ?? 0
                item.certDaysLeft = days
                parts.append("最早到期还剩 \(days) 天")
            } else {
                parts.append("接口未返回到期时间")
            }
            item.certSummary = parts.joined(separator: "；")
        } catch {
            item.certSummary = "证书读取失败"
            item.certError = error.localizedDescription
        }
        return item
    }

    private static func parseDate(_ raw: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: raw) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: raw)
    }

    private static func probeHTTPS(host: String) async -> (ok: Bool, status: Int?, durationMs: Int, summary: String) {
        guard let url = URL(string: "https://\(host)/") else {
            return (false, nil, 0, "主机名无效")
        }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 10
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.setValue("CF-Manager-HealthCheck", forHTTPHeaderField: "User-Agent")
        let started = Date()
        do {
            let (_, response) = try await session.data(for: request)
            let duration = Int(Date().timeIntervalSince(started) * 1000)
            guard let http = response as? HTTPURLResponse else {
                return (false, nil, duration, "\(host) 无有效 HTTPS 响应")
            }
            if http.statusCode == 405 || http.statusCode == 501 {
                var getRequest = URLRequest(url: url)
                getRequest.httpMethod = "GET"
                getRequest.setValue("bytes=0-0", forHTTPHeaderField: "Range")
                let getStarted = Date()
                let (_, getResponse) = try await session.data(for: getRequest)
                let getDuration = Int(Date().timeIntervalSince(getStarted) * 1000)
                if let getHTTP = getResponse as? HTTPURLResponse {
                    return (true, getHTTP.statusCode, getDuration,
                            "\(host) HTTPS \(getHTTP.statusCode)，\(getDuration) ms")
                }
            }
            return (true, http.statusCode, duration,
                    "\(host) HTTPS \(http.statusCode)，\(duration) ms")
        } catch {
            let duration = Int(Date().timeIntervalSince(started) * 1000)
            return (false, nil, duration, "\(host) HTTPS 探活失败：\(error.localizedDescription)")
        }
    }
}

struct HealthOverviewView: View {
    @StateObject private var vm: HealthOverviewViewModel
    @State private var showAccountPicker = false

    init(api: CloudflareAPI) {
        _vm = StateObject(wrappedValue: HealthOverviewViewModel(api: api))
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    BrandBadge(icon: "heart.text.square.fill", side: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(vm.abnormalCount == 0 ? "暂未发现异常" : "\(vm.abnormalCount) 个域名需要留意")
                            .font(.headline)
                        Text(lastCheckedText)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    if vm.isLoading { ProgressView() }
                }
                .padding(.vertical, 4)

                if let account = vm.selectedAccount, vm.accounts.count > 1 {
                    Button {
                        showAccountPicker = true
                    } label: {
                        HStack {
                            Image(systemName: "building.2").foregroundColor(.blue)
                            Text(account.name).foregroundColor(.primary).lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.down")
                                .font(.caption).foregroundColor(.secondary)
                        }
                    }
                }
                if let error = vm.errorMessage {
                    Text(error).font(.caption).foregroundColor(.red)
                }
            }

            Section(header: Text("域名（\(vm.zones.count)）")) {
                if vm.zones.isEmpty && !vm.isLoading {
                    Text("暂无域名或凭证没有 Zone:Read 权限")
                        .font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.zones) { item in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(item.zone.name)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Spacer()
                            StatusPill(text: item.statusText, color: item.statusColor)
                        }
                        healthLine(icon: "arrow.triangle.branch", text: item.dnsSummary)
                        if let error = item.dnsError {
                            healthLine(icon: "exclamationmark.triangle", text: error, color: .red)
                        }
                        healthLine(
                            icon: "network",
                            text: item.probeSummary,
                            color: item.probeOK == false ? .orange : .secondary
                        )
                        healthLine(icon: "lock.shield", text: item.certSummary)
                        if let error = item.certError {
                            healthLine(icon: "exclamationmark.triangle", text: error, color: .red)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Section(header: Text("Workers 与存储")) {
                healthMetricRow(
                    title: "Workers",
                    value: vm.workerCount.map { "\($0) 个" } ?? "读取失败",
                    detail: vm.workerError ?? metricsText
                )
                if let error = vm.metricsError {
                    Text("近 24 小时调用指标不可用：\(error)\n需要 Account Analytics:Read 权限，套餐或数据集不支持时也会失败。")
                        .font(.caption).foregroundColor(.orange)
                }
                healthMetricRow(
                    title: "KV 命名空间",
                    value: vm.kvCount.map { "\($0) 个" } ?? "读取失败",
                    detail: vm.kvError ?? "免费版参考：每天读取 10 万次、写入 1000 次，以账户套餐为准"
                )
                healthMetricRow(
                    title: "R2 存储桶",
                    value: vm.r2Count.map { "\($0) 个" } ?? "读取失败",
                    detail: vm.r2Error ?? r2UsageText
                )
                if let error = vm.r2UsageError, vm.r2Error == nil {
                    Text("R2 用量不可用：\(error)")
                        .font(.caption).foregroundColor(.orange)
                }
                healthMetricRow(
                    title: "D1 数据库",
                    value: vm.d1Count.map { "\($0) 个" } ?? "读取失败",
                    detail: vm.d1Error ?? "免费版参考：5 GB 存储、每天读 500 万行，以账户套餐为准"
                )
                healthMetricRow(
                    title: "Queues 队列",
                    value: vm.queueCount.map { "\($0) 个" } ?? "读取失败",
                    detail: vm.queueError ?? vm.queueBacklog.map { "积压共 \($0) 条消息（前 20 个队列）" } ?? "积压指标不可用或暂无队列"
                )
                healthMetricRow(
                    title: "Tunnel",
                    value: vm.tunnelTotal.map { "\(vm.tunnelOnline ?? 0)/\($0) 在线" } ?? "读取失败",
                    detail: vm.tunnelError ?? "healthy/degraded 或有连接器视为在线"
                )
                healthMetricRow(
                    title: "Email Routing",
                    value: vm.emailEnabledCount.map { "\($0) 个域名已启用" } ?? "不可用",
                    detail: vm.emailCheckedCount > 0
                        ? "已检查 \(vm.emailCheckedCount) 个域名"
                        : "需要 Zone Email Routing:Read，或域名未启用"
                )
                healthMetricRow(
                    title: "Registrar 域名到期",
                    value: vm.registrarSummary ?? "读取失败",
                    detail: vm.registrarError ?? "到期前请确认自动续费与付款方式"
                )
                Text("免费额度只是提示，不代替 Cloudflare 账单页；Workers 免费版参考每天 10 万次请求，R2 参考 10 GB 存储。")
                    .font(.caption2).foregroundColor(.secondary)
            }
        }
        .navigationTitle("健康总览")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .refreshable { await vm.load() }
        .task { await vm.load() }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    Task { await vm.load() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(vm.isLoading)
            }
        }
        .sheet(isPresented: $showAccountPicker) {
            NavigationView {
                List {
                    ForEach(vm.accounts) { account in
                        HStack {
                            Image(systemName: account.id == vm.selectedAccountID ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(account.id == vm.selectedAccountID ? .green : .secondary)
                            Text(account.name)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            Task {
                                await vm.switchAccount(account.id)
                                showAccountPicker = false
                            }
                        }
                    }
                }
                .navigationTitle("选择账户")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("完成") { showAccountPicker = false }
                    }
                }
            }
        }
        .onAppear {
            RemoteLog.shared.log(event: "page_view", detail: "health_overview")
        }
    }

    private var lastCheckedText: String {
        guard let date = vm.lastChecked else {
            return vm.isLoading ? "正在检查…" : "尚未检查"
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return "最近检查 \(formatter.string(from: date))，下拉可刷新"
    }

    private var metricsText: String {
        guard let metrics = vm.metrics else { return "近 24 小时指标读取中" }
        return "近 24 小时请求 \(Int(metrics.requests))，错误 \(Int(metrics.errors))，错误率 \(metrics.errorRateText)"
    }

    private var r2UsageText: String {
        guard let usage = vm.r2Usage else { return "用量读取中或需要 Account Analytics:Read" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return "对象 \(Int(usage.objectCount)) 个，约 \(formatter.string(fromByteCount: Int64(usage.totalSize)))"
    }

    private func healthLine(icon: String, text: String, color: Color = .secondary) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: icon)
                .font(.caption2)
                .foregroundColor(color)
                .frame(width: 14)
            Text(text)
                .font(.caption)
                .foregroundColor(color)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func healthMetricRow(title: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.subheadline.weight(.medium))
                Spacer()
                Text(value).font(.subheadline.weight(.semibold))
            }
            Text(detail)
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }
}
