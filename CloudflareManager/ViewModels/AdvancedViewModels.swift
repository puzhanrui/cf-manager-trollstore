import SwiftUI

// MARK: - 安全与应急

@MainActor
final class SecurityEmergencyViewModel: ObservableObject {
    @Published var settings: [CFZoneSetting] = []
    @Published var ipRules: [CFIPAccessRule] = []
    @Published var lockdowns: [CFZoneLockdown] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var toast: String?

    let api: CloudflareAPI
    let zone: CFZone

    init(api: CloudflareAPI, zone: CFZone) {
        self.api = api
        self.zone = zone
    }

    var securityLevel: String {
        settings.first { $0.id == "security_level" }?.value.description ?? "medium"
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        settings = (try? await api.fetchZoneSettings(zoneID: zone.id)) ?? settings
        ipRules = (try? await api.fetchIPAccessRules(zoneID: zone.id)) ?? ipRules
        lockdowns = (try? await api.fetchZoneLockdowns(zoneID: zone.id)) ?? lockdowns
    }

    func setSecurityLevel(_ level: String) async {
        do {
            let updated = try await api.updateZoneSetting(
                zoneID: zone.id,
                settingID: "security_level",
                value: .string(level)
            )
            if let index = settings.firstIndex(where: { $0.id == "security_level" }) {
                settings[index] = updated
            } else {
                settings.append(updated)
            }
            showToast(level == "under_attack" ? "已开启 Under Attack 模式" : "安全级别已更新")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func addIPRule(mode: String, target: String, value: String, notes: String) async -> Bool {
        let draft = CFIPAccessRuleDraft(
            mode: mode,
            notes: notes,
            configuration: CFIPAccessRuleConfigurationDraft(target: target, value: value)
        )
        do {
            try await api.createIPAccessRule(zoneID: zone.id, draft: draft)
            ipRules = (try? await api.fetchIPAccessRules(zoneID: zone.id)) ?? ipRules
            showToast("访问规则已添加")
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func deleteIPRule(_ rule: CFIPAccessRule) async {
        do {
            try await api.deleteIPAccessRule(zoneID: zone.id, ruleID: rule.id)
            ipRules.removeAll { $0.id == rule.id }
            showToast("规则已删除")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func addLockdown(description: String, urls: [String], ips: [String]) async -> Bool {
        let draft = CFZoneLockdownDraft(
            description: description,
            urls: urls,
            configurations: ips.map { CFZoneLockdownConfigurationDraft(target: "ip", value: $0) },
            paused: false
        )
        do {
            try await api.createZoneLockdown(zoneID: zone.id, draft: draft)
            lockdowns = (try? await api.fetchZoneLockdowns(zoneID: zone.id)) ?? lockdowns
            showToast("Zone Lockdown 已创建")
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func deleteLockdown(_ item: CFZoneLockdown) async {
        do {
            try await api.deleteZoneLockdown(zoneID: zone.id, lockdownID: item.id)
            lockdowns.removeAll { $0.id == item.id }
            showToast("Lockdown 已删除")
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

// MARK: - SSL 与证书

@MainActor
final class SSLCertificatesViewModel: ObservableObject {
    @Published var dnssec: CFDNSSEC?
    @Published var universalEnabled: Bool?
    @Published var certPacks: [CFCertificatePack] = []
    @Published var originCerts: [CFOriginCACertificate] = []
    @Published var caaRecords: [CFDNSRecord] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var toast: String?

    let api: CloudflareAPI
    let zone: CFZone

    init(api: CloudflareAPI, zone: CFZone) {
        self.api = api
        self.zone = zone
    }

    var dnssecActive: Bool { dnssec?.status == "active" }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        dnssec = try? await api.fetchDNSSEC(zoneID: zone.id)
        universalEnabled = (try? await api.fetchUniversalSSL(zoneID: zone.id))?.enabled
        certPacks = (try? await api.fetchCertificatePacks(zoneID: zone.id)) ?? []
        originCerts = (try? await api.fetchOriginCACertificates(zoneID: zone.id)) ?? []
        let records = (try? await api.fetchRecords(zoneID: zone.id)) ?? []
        caaRecords = records.filter { $0.type.uppercased() == "CAA" }
    }

    func toggleDNSSEC() async {
        let target = !dnssecActive
        do {
            dnssec = try await api.updateDNSSEC(zoneID: zone.id, active: target)
            showToast(target ? "DNSSEC 已开启" : "DNSSEC 已关闭")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func toggleUniversalSSL() async {
        let target = !(universalEnabled ?? false)
        do {
            let updated = try await api.updateUniversalSSL(zoneID: zone.id, enabled: target)
            universalEnabled = updated.enabled ?? target
            showToast(target ? "通用 SSL 已开启" : "通用 SSL 已关闭")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func revokeOriginCert(_ cert: CFOriginCACertificate) async {
        guard let certID = cert.id else {
            errorMessage = "无法确定证书 ID"
            return
        }
        do {
            try await api.revokeOriginCACertificate(certID: certID)
            originCerts.removeAll { $0.uid == cert.uid }
            showToast("证书已吊销")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func addCAA(issuer: String) async -> Bool {
        let trimmed = issuer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "签发机构不能为空"
            return false
        }
        let draft = DNSRecordDraft(
            type: "CAA",
            name: zone.name,
            content: "0 issue \"\(trimmed)\"",
            ttl: 1,
            proxied: false,
            priority: nil
        )
        let snapshot = await api.dnsSnapshot(zoneID: zone.id)
        do {
            _ = try await api.createRecord(zoneID: zone.id, draft: draft)
            api.recordHistory(
                zoneID: zone.id,
                zoneName: zone.name,
                kind: "dns_caa_create",
                title: "新增 CAA 记录",
                detail: "\(zone.name)：新增 CAA 记录。变更前快照共 \(snapshot?.count ?? 0) 条。",
                reversible: snapshot != nil,
                snapshot: snapshot
            )
            let records = (try? await api.fetchRecords(zoneID: zone.id)) ?? []
            caaRecords = records.filter { $0.type.uppercased() == "CAA" }
            showToast("CAA 记录已添加")
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func deleteCAA(_ record: CFDNSRecord) async {
        let snapshot = await api.dnsSnapshot(zoneID: zone.id)
        do {
            try await api.deleteRecord(zoneID: zone.id, recordID: record.id)
            caaRecords.removeAll { $0.id == record.id }
            api.recordHistory(
                zoneID: zone.id,
                zoneName: zone.name,
                kind: "dns_caa_delete",
                title: "删除 CAA 记录",
                detail: "\(zone.name)：删除 CAA 记录。删除前快照共 \(snapshot?.count ?? 0) 条。",
                reversible: snapshot != nil,
                snapshot: snapshot
            )
            showToast("CAA 记录已删除")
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

// MARK: - 缓存与性能

@MainActor
final class CachePerformanceViewModel: ObservableObject {
    @Published var settings: [CFZoneSetting] = []
    @Published var rulesetID: String?
    @Published var rules: [CFCacheRule] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var toast: String?

    let api: CloudflareAPI
    let zone: CFZone

    init(api: CloudflareAPI, zone: CFZone) {
        self.api = api
        self.zone = zone
    }

    func setting(_ id: String) -> CFZoneSetting? {
        settings.first { $0.id == id }
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        settings = (try? await api.fetchZoneSettings(zoneID: zone.id)) ?? settings
        do {
            let ruleset = try await api.fetchCacheRuleset(zoneID: zone.id)
            rulesetID = ruleset.id
            rules = ruleset.rules ?? []
        } catch {
            rulesetID = nil
            rules = []
        }
    }

    func update(id: String, value: CFSettingValue) async {
        do {
            let updated = try await api.updateZoneSetting(zoneID: zone.id, settingID: id, value: value)
            if let index = settings.firstIndex(where: { $0.id == id }) {
                settings[index] = updated
            } else {
                settings.append(updated)
            }
            showToast("设置已更新")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func addCacheRule(expression: String, description: String, bypass: Bool, edgeTTL: Int, browserTTL: Int) async -> Bool {
        let params: CFCacheRuleActionParameters
        if bypass {
            params = CFCacheRuleActionParameters(cache: false, edgeTTL: nil, browserTTL: nil)
        } else {
            params = CFCacheRuleActionParameters(
                cache: true,
                edgeTTL: CFCacheTTL(mode: "override_origin", defaultValue: edgeTTL),
                browserTTL: browserTTL > 0 ? CFCacheTTL(mode: "override_origin", defaultValue: browserTTL) : nil
            )
        }
        let rule = CFCacheRuleCreate(
            action: "set_cache_settings",
            description: description,
            expression: expression,
            enabled: true,
            actionParameters: params
        )
        do {
            try await api.createCacheRule(zoneID: zone.id, rulesetID: rulesetID, rule: rule)
            let ruleset = try await api.fetchCacheRuleset(zoneID: zone.id)
            rulesetID = ruleset.id
            rules = ruleset.rules ?? []
            showToast("缓存规则已创建")
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func deleteCacheRule(_ rule: CFCacheRule) async {
        guard let rulesetID = rulesetID, let ruleID = rule.ruleID else {
            errorMessage = "无法确定规则 ID，请刷新后重试"
            return
        }
        do {
            try await api.deleteCacheRule(zoneID: zone.id, rulesetID: rulesetID, ruleID: ruleID)
            rules.removeAll { $0.id == rule.id }
            showToast("缓存规则已删除")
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

// MARK: - Workers 生态（Pages / R2 / Queues）

@MainActor
final class EcosystemViewModel: ObservableObject {
    @Published var accounts: [CFAccountInfo] = []
    @Published var selectedAccountID: String?
    @Published var pagesProjects: [CFPagesProject] = []
    @Published var r2Buckets: [CFR2Bucket] = []
    @Published var queues: [CFQueue] = []
    @Published var d1Databases: [CFD1Database] = []
    @Published var pagesError: String?
    @Published var r2Error: String?
    @Published var queuesError: String?
    @Published var d1Error: String?
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var toast: String?

    let api: CloudflareAPI

    init(api: CloudflareAPI) {
        self.api = api
    }

    var selectedAccount: CFAccountInfo? {
        accounts.first { $0.id == selectedAccountID }
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            if accounts.isEmpty {
                accounts = try await api.fetchAccounts()
                if selectedAccountID == nil || !accounts.contains(where: { $0.id == selectedAccountID }) {
                    selectedAccountID = accounts.first?.id
                }
            }
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        await loadEcosystem()
    }

    func switchAccount(_ id: String) async {
        selectedAccountID = id
        pagesProjects = []
        r2Buckets = []
        queues = []
        d1Databases = []
        await loadEcosystem()
    }

    func loadEcosystem() async {
        guard let accountID = selectedAccountID else { return }
        pagesError = nil
        r2Error = nil
        queuesError = nil
        d1Error = nil
        do {
            pagesProjects = try await api.fetchPagesProjects(accountID: accountID)
        } catch {
            pagesProjects = []
            pagesError = error.localizedDescription
        }
        do {
            r2Buckets = try await api.fetchR2Buckets(accountID: accountID)
        } catch {
            r2Buckets = []
            r2Error = error.localizedDescription
        }
        do {
            queues = try await api.fetchQueues(accountID: accountID)
        } catch {
            queues = []
            queuesError = error.localizedDescription
        }
        do {
            d1Databases = try await api.fetchD1Databases(accountID: accountID)
        } catch {
            d1Databases = []
            d1Error = error.localizedDescription
        }
    }

    func createR2Bucket(name: String, locationHint: String, storageClass: String) async {
        guard let accountID = selectedAccountID else { return }
        var draft = CFR2BucketCreate(name: name)
        draft.locationHint = locationHint.isEmpty ? nil : locationHint
        draft.storageClass = storageClass.isEmpty ? nil : storageClass
        await performCreate(kind: "r2_bucket_create", title: "新建 R2 存储桶", detail: "桶 \(name)") {
            _ = try await self.api.createR2Bucket(accountID: accountID, draft: draft)
        }
    }

    func createQueue(name: String) async {
        guard let accountID = selectedAccountID else { return }
        await performCreate(kind: "queue_create", title: "新建队列", detail: "队列 \(name)") {
            _ = try await self.api.createQueue(
                accountID: accountID,
                draft: CFQueueCreate(queueName: name)
            )
        }
    }

    func createD1Database(name: String, locationHint: String) async {
        guard let accountID = selectedAccountID else { return }
        var draft = CFD1Create(name: name)
        draft.primaryLocationHint = locationHint.isEmpty ? nil : locationHint
        await performCreate(kind: "d1_database_create", title: "新建 D1 数据库", detail: "数据库 \(name)") {
            _ = try await self.api.createD1Database(accountID: accountID, draft: draft)
        }
    }

    private func performCreate(
        kind: String,
        title: String,
        detail: String,
        operation: () async throws -> Void
    ) async {
        let started = Date()
        do {
            try await operation()
            api.recordHistory(kind: kind, title: title, detail: detail, reversible: false)
            RemoteLog.shared.log(
                event: "data_platform_create_succeeded",
                durationMs: Int(Date().timeIntervalSince(started) * 1000),
                detail: kind
            )
            showToast("已创建")
            await loadEcosystem()
        } catch {
            errorMessage = error.localizedDescription
            RemoteLog.shared.log(
                event: "data_platform_create_failed",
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

// MARK: - Workers Cron 定时触发

@MainActor
final class WorkerCronViewModel: ObservableObject {
    @Published var crons: [String] = []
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
        defer { isLoading = false }
        do {
            let schedules = try await api.fetchWorkerSchedules(accountID: accountID, scriptName: scriptName)
            crons = schedules.compactMap { $0.cron }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func add(_ cron: String) async -> Bool {
        let trimmed = cron.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "Cron 表达式不能为空"
            return false
        }
        let next = crons + [trimmed]
        do {
            try await api.updateWorkerSchedules(accountID: accountID, scriptName: scriptName, crons: next)
            crons = next
            showToast("定时触发已保存")
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func remove(_ cron: String) async {
        let next = crons.filter { $0 != cron }
        do {
            try await api.updateWorkerSchedules(accountID: accountID, scriptName: scriptName, crons: next)
            crons = next
            showToast("已移除定时触发")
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

// MARK: - Token 权限自检

struct DiagnosticCheck: Identifiable {
    let id = UUID()
    let title: String
    let detail: String
    let passed: Bool
    let message: String
}

@MainActor
final class TokenDiagnosticsViewModel: ObservableObject {
    @Published var tokenStatus: CFTokenStatus?
    @Published var tokenMessage: String?
    @Published var checks: [DiagnosticCheck] = []
    @Published var isRunning = false

    let api: CloudflareAPI

    init(api: CloudflareAPI) {
        self.api = api
    }

    func run() async {
        isRunning = true
        checks = []
        tokenStatus = nil
        tokenMessage = nil
        defer { isRunning = false }

        do {
            tokenStatus = try await api.verifyToken()
        } catch {
            tokenMessage = error.localizedDescription
        }

        var firstZoneID: String?
        var firstAccountID: String?

        do {
            let zones = try await api.fetchZones()
            firstZoneID = zones.first?.id
            checks.append(DiagnosticCheck(
                title: "域名列表（Zone:Read）",
                detail: "读取到 \(zones.count) 个域名",
                passed: true,
                message: "成功"
            ))
        } catch {
            checks.append(DiagnosticCheck(
                title: "域名列表（Zone:Read）",
                detail: "无法读取域名",
                passed: false,
                message: error.localizedDescription
            ))
        }

        do {
            let accounts = try await api.fetchAccounts()
            firstAccountID = accounts.first?.id
            checks.append(DiagnosticCheck(
                title: "账户列表",
                detail: "读取到 \(accounts.count) 个账户",
                passed: true,
                message: "成功"
            ))
        } catch {
            checks.append(DiagnosticCheck(
                title: "账户列表",
                detail: "无法读取账户",
                passed: false,
                message: error.localizedDescription
            ))
        }

        if let zoneID = firstZoneID {
            await probe("DNS 记录（DNS:Read）", "读取 DNS 记录") {
                _ = try await self.api.fetchRecords(zoneID: zoneID)
            }
            await probe("Workers 路由（Workers Routes:Read）", "读取 Workers 路由") {
                _ = try await self.api.fetchRoutes(zoneID: zoneID)
            }
            await probe("域名设置（Zone Settings:Read）", "读取 zone settings") {
                _ = try await self.api.fetchZoneSettings(zoneID: zoneID)
            }
            await probe("防火墙规则（Firewall Services:Read）", "读取防火墙规则") {
                _ = try await self.api.fetchFirewallRules(zoneID: zoneID)
            }
            await probe("Page Rules（Page Rules:Read）", "读取 Page Rules") {
                _ = try await self.api.fetchPageRules(zoneID: zoneID)
            }
            await probe("DNSSEC（DNSSEC:Read）", "读取 DNSSEC 配置") {
                _ = try await self.api.fetchDNSSEC(zoneID: zoneID)
            }
            await probe("IP 访问规则（Firewall Services:Read）", "读取 IP 访问规则") {
                _ = try await self.api.fetchIPAccessRules(zoneID: zoneID)
            }
            await probe("Zone Lockdown（Firewall Services:Read）", "读取 Zone Lockdown") {
                _ = try await self.api.fetchZoneLockdowns(zoneID: zoneID)
            }
            await probe("SSL 证书包（SSL and Certificates:Read）", "读取证书包") {
                _ = try await self.api.fetchCertificatePacks(zoneID: zoneID)
            }
            await probe("Origin CA（Origin CA:Read）", "读取 Origin CA 证书") {
                _ = try await self.api.fetchOriginCACertificates(zoneID: zoneID)
            }
            await probe("缓存规则（Cache Rules:Read）", "读取 Cache Rules") {
                _ = try await self.api.fetchCacheRuleset(zoneID: zoneID)
            }
            await probe("流量分析（Analytics:Read）", "读取流量统计") {
                _ = try await self.api.fetchAnalytics(zoneID: zoneID, days: 1)
            }
            await probe("Email Routing（Zone Email Routing:Read）", "读取首个域名的邮件转发状态") {
                _ = try await self.api.fetchEmailRoutingSettings(zoneID: zoneID)
            }
            await probe("WAF 自定义规则（Zone WAF:Read）", "读取 WAF 入口规则集") {
                _ = try await self.api.fetchPhaseEntrypoint(
                    zoneID: zoneID, phase: "http_request_firewall_custom"
                )
            }
            await probe("限流规则（Rate Limiting:Read）", "读取限流入口规则集") {
                _ = try await self.api.fetchPhaseEntrypoint(
                    zoneID: zoneID, phase: "http_ratelimit"
                )
            }
            await probe("重定向/Transform（Transform Rules:Read）", "读取重定向入口规则集") {
                _ = try await self.api.fetchPhaseEntrypoint(
                    zoneID: zoneID, phase: "http_request_dynamic_redirect"
                )
            }
            await probe("Zone 分析 GraphQL（Zone Analytics:Read）", "读取近 24 小时分析") {
                _ = try await self.api.fetchZoneAnalytics(zoneID: zoneID, days: 1)
            }
        } else {
            checks.append(DiagnosticCheck(
                title: "域名级权限",
                detail: "未找到可用域名，跳过",
                passed: false,
                message: "没有可测试的域名"
            ))
        }

        if let accountID = firstAccountID {
            var firstWorkerName: String?
            await probe("Workers（Workers Scripts:Read）", "读取 Workers 脚本") {
                let workers = try await self.api.fetchWorkers(accountID: accountID)
                firstWorkerName = workers.first?.id
            }
            await probe("Workers 自定义域名（Workers Scripts:Read）", "读取自定义域名") {
                _ = try await self.api.fetchWorkerDomains(accountID: accountID)
            }
            await probe("Workers 指标（Account Analytics:Read）", "GraphQL 近 24 小时调用指标") {
                _ = try await self.api.fetchWorkerMetrics(accountID: accountID, hours: 24)
            }
            if let workerName = firstWorkerName {
                await probe("Workers 版本（Workers Scripts:Read）", "读取首个 Worker 的版本") {
                    _ = try await self.api.fetchWorkerVersions(accountID: accountID, scriptName: workerName)
                }
                await probe("Workers 部署（Workers Scripts:Read）", "读取首个 Worker 的部署记录") {
                    _ = try await self.api.fetchWorkerDeployments(accountID: accountID, scriptName: workerName)
                }
                await probe("Workers Tail（Workers Tail:Read）", "读取首个 Worker 的 Tail 会话列表（不创建）") {
                    _ = try await self.api.fetchWorkerTails(accountID: accountID, scriptName: workerName)
                }
                await probe("Workers Bindings（Workers Scripts:Read）", "读取首个 Worker 的绑定设置") {
                    _ = try await self.api.fetchWorkerSettings(accountID: accountID, scriptName: workerName)
                }
            } else {
                checks.append(DiagnosticCheck(
                    title: "Workers 版本/部署/Tail/Bindings",
                    detail: "账户下没有 Worker，跳过",
                    passed: false,
                    message: "没有可测试的 Worker"
                ))
            }
            await probe("KV（Workers KV Storage:Read）", "读取 KV 命名空间") {
                _ = try await self.api.fetchKVNamespaces(accountID: accountID)
            }
            await probe("Pages（Cloudflare Pages:Read）", "读取 Pages 项目") {
                _ = try await self.api.fetchPagesProjects(accountID: accountID)
            }
            await probe("R2（Workers R2 Storage:Read）", "读取 R2 存储桶") {
                _ = try await self.api.fetchR2Buckets(accountID: accountID)
            }
            await probe("Queues（Queues:Read）", "读取队列列表") {
                _ = try await self.api.fetchQueues(accountID: accountID)
            }
            await probe("D1（D1:Read）", "读取 D1 数据库列表") {
                _ = try await self.api.fetchD1Databases(accountID: accountID)
            }
            await probe("Tunnel（Cloudflare Tunnel:Read）", "读取 Tunnel 列表") {
                _ = try await self.api.fetchTunnels(accountID: accountID)
            }
            await probe("Access 应用（Access: Apps and Policies:Read）", "读取 Access 应用列表") {
                _ = try await self.api.fetchAccessApps(accountID: accountID)
            }
            await probe("Gateway 规则（Zero Trust:Read）", "读取 Gateway 规则") {
                _ = try await self.api.fetchGatewayRules(accountID: accountID)
            }
            await probe("IP 列表（Account Filter Lists:Read）", "读取规则列表") {
                _ = try await self.api.fetchRuleLists(accountID: accountID)
            }
            await probe("Turnstile（Account Turnstile:Read）", "读取 Turnstile 站点") {
                _ = try await self.api.fetchTurnstileWidgets(accountID: accountID)
            }
            await probe("审计日志（Account Audit Logs:Read）", "读取最近一页审计日志") {
                _ = try await self.api.fetchAuditLogs(
                    accountID: accountID, page: 1, perPage: 1,
                    actorEmail: "", actionType: ""
                )
            }
            await probe("Registrar 域名（Registrar:Read）", "读取注册域名与到期日") {
                _ = try await self.api.fetchRegistrarDomains(accountID: accountID)
            }
            await probe("Email 目标地址（Zone Email Routing:Read）", "读取目标地址列表") {
                _ = try await self.api.fetchEmailAddresses(accountID: accountID)
            }
            // 写权限无法只读探测，明确写清本批所需权限名。
            checks.append(DiagnosticCheck(
                title: "全部写操作权限（无法只读探测）",
                detail: "DNS/DDNS/模板需 DNS:Edit；域名设置需 Zone Settings:Edit；暂停解析需 Zone:Edit；清缓存需 Cache Purge；旧防火墙/IP/Lockdown 需 Firewall Services:Edit；旧 Page Rules 需 Page Rules:Edit；SSL/DNSSEC 需 SSL and Certificates:Edit、DNSSEC:Edit；Origin CA 吊销需 Origin CA:Edit；Cache Rules 需 Cache Rules:Edit；Workers/路由/Bindings/版本回滚/Secrets/Cron 需 Workers Scripts:Edit 与 Workers Routes:Edit；KV 需 Workers KV Storage:Edit；Pages 需 Cloudflare Pages:Edit；R2 需 Workers R2 Storage:Edit，对象另需 R2 S3 令牌；Queues 需 Queues:Edit；D1 需 D1:Edit；Email Routing 需 Zone Email Routing:Edit；Tunnel 需 Cloudflare Tunnel:Edit；Access 策略需 Access: Apps and Policies:Edit；WAF/限流/重定向/Transform 需 Zone WAF:Edit、Rate Limiting:Edit、Transform Rules:Edit；IP 列表需 Account Filter Lists:Edit；Turnstile 需 Account Turnstile:Edit",
                passed: true,
                message: "如写操作报 10000，请按此补权限"
            ))
        } else {
            checks.append(DiagnosticCheck(
                title: "账户级权限",
                detail: "未找到可用账户，跳过",
                passed: false,
                message: "没有可测试的账户"
            ))
        }
    }

    private func probe(_ title: String, _ detail: String, _ op: () async throws -> Void) async {
        do {
            try await op()
            checks.append(DiagnosticCheck(
                title: title,
                detail: detail + "：成功",
                passed: true,
                message: "成功"
            ))
        } catch {
            checks.append(DiagnosticCheck(
                title: title,
                detail: detail + "：失败",
                passed: false,
                message: error.localizedDescription
            ))
        }
    }
}
