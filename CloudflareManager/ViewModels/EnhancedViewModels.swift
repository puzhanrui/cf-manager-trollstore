import SwiftUI

// MARK: - DNS 增强（扩展现有 DNSRecordViewModel）

extension DNSRecordViewModel {

    /// 批量删除选中的记录，完成后刷新列表。
    func deleteMany(_ records: [CFDNSRecord]) async {
        let snapshot = self.records.map(DNSRecordSnapshot.init)
        let summary = await api.deleteRecords(zoneID: zoneID, ids: records.map { $0.id })
        api.recordHistory(
            zoneID: zoneID,
            zoneName: zoneName,
            kind: "dns_batch_delete",
            title: "批量删除 DNS 记录",
            detail: "\(zoneName)：请求删除 \(records.count) 条，成功 \(summary.succeeded) 条，失败 \(summary.failures.count) 条。删除前快照共 \(snapshot.count) 条。",
            reversible: true,
            snapshot: snapshot
        )
        if summary.succeeded > 0 {
            let deletedIDs = Set(records.filter { r in
                !summary.failures.contains { $0.hasPrefix(r.id) }
            }.map { $0.id })
            self.records.removeAll { deletedIDs.contains($0.id) }
            showToast("已删除 \(summary.succeeded) 条记录")
        }
        if !summary.failures.isEmpty {
            errorMessage = summary.failures.joined(separator: "\n")
        }
    }

    /// 导入 BIND 文本，逐条创建，完成后刷新。
    func importBIND(_ text: String, zoneName: String) async -> DNSImportSummary {
        let parsed = BINDParser.parse(text, zoneName: zoneName)
        let snapshot = await api.dnsSnapshot(zoneID: zoneID) ?? records.map(DNSRecordSnapshot.init)
        let summary = await api.createRecords(zoneID: zoneID, drafts: parsed.drafts)
        api.recordHistory(
            zoneID: zoneID,
            zoneName: zoneName,
            kind: "dns_bind_import",
            title: "BIND 导入 DNS",
            detail: "\(zoneName)：解析 \(parsed.drafts.count) 条，成功导入 \(summary.succeeded) 条，失败 \(summary.failures.count) 条。导入前快照共 \(snapshot.count) 条。",
            reversible: true,
            snapshot: snapshot
        )
        await load()
        if summary.succeeded > 0 { showToast("已导入 \(summary.succeeded) 条记录") }
        return summary
    }
}

// MARK: - 域名设置

@MainActor
final class ZoneSettingsViewModel: ObservableObject {
    @Published var settings: [CFZoneSetting] = []
    @Published var zone: CFZone
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var toast: String?

    let api: CloudflareAPI

    init(api: CloudflareAPI, zone: CFZone) {
        self.api = api
        self.zone = zone
    }

    func setPaused(_ paused: Bool) async {
        do {
            let updated = try await api.setZonePaused(zoneID: zone.id, paused: paused)
            zone = updated
            showToast(paused ? "域名已暂停" : "域名已恢复")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            settings = try await api.fetchZoneSettings(zoneID: zone.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func setting(_ id: String) -> CFZoneSetting? {
        settings.first { $0.id == id }
    }

    func update(id: String, value: CFSettingValue) async {
        do {
            let updated = try await api.updateZoneSetting(zoneID: zone.id, settingID: id, value: value)
            if let index = settings.firstIndex(where: { $0.id == id }) {
                settings[index] = updated
            }
            showToast("设置已更新")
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

// MARK: - 安全与规则

@MainActor
final class SecurityViewModel: ObservableObject {
    @Published var firewallRules: [CFFirewallRule] = []
    @Published var pageRules: [CFPageRule] = []
    @Published var analytics: CFAnalyticsTotals?
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var toast: String?

    let api: CloudflareAPI
    let zone: CFZone

    init(api: CloudflareAPI, zone: CFZone) {
        self.api = api
        self.zone = zone
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            async let rules = api.fetchFirewallRules(zoneID: zone.id)
            async let pages = api.fetchPageRules(zoneID: zone.id)
            async let stats = api.fetchAnalytics(zoneID: zone.id, days: 7)
            firewallRules = try await rules
            pageRules = try await pages
            analytics = try await stats
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func addFirewallRule(action: String, expression: String, description: String) async {
        let draft = CFFirewallRuleDraft(
            action: action,
            description: description,
            filter: CFFirewallFilterDraft(expression: expression, description: description)
        )
        do {
            try await api.createFirewallRule(zoneID: zone.id, draft: draft)
            await load()
            showToast("防火墙规则已创建")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteFirewallRule(_ rule: CFFirewallRule) async {
        guard let filterID = rule.filter?.id else {
            errorMessage = "无法确定规则过滤器 ID，请刷新后重试"
            return
        }
        do {
            try await api.deleteFirewallRule(zoneID: zone.id, ruleID: rule.id, filterID: filterID)
            firewallRules.removeAll { $0.id == rule.id }
            showToast("规则已删除")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func addPageRule(pattern: String, actionID: String, value: String) async {
        let draft = CFPageRuleDraft(
            targets: [CFPageRuleTargetDraft(
                target: "url",
                constraint: CFPageRuleConstraintDraft(operator: "matches", value: pattern)
            )],
            actions: [CFPageRuleActionDraft(id: actionID, value: value)],
            priority: pageRules.count + 1,
            status: "active"
        )
        do {
            try await api.createPageRule(zoneID: zone.id, draft: draft)
            await load()
            showToast("Page Rule 已创建")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deletePageRule(_ rule: CFPageRule) async {
        do {
            try await api.deletePageRule(zoneID: zone.id, ruleID: rule.id)
            pageRules.removeAll { $0.id == rule.id }
            showToast("Page Rule 已删除")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func togglePageRule(_ rule: CFPageRule) async {
        let active = rule.status != "active"
        do {
            try await api.setPageRuleStatus(zoneID: zone.id, ruleID: rule.id, active: active)
            if let index = pageRules.firstIndex(where: { $0.id == rule.id }) {
                let updated = CFPageRule(
                    id: rule.id, status: active ? "active" : "paused",
                    priority: rule.priority, targets: rule.targets,
                    actions: rule.actions, modifiedOn: rule.modifiedOn
                )
                pageRules[index] = updated
            }
            showToast(active ? "规则已启用" : "规则已暂停")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func purge(files: [String]) async {
        do {
            try await api.purgeCacheFiles(zoneID: zone.id, files: files)
            api.recordHistory(
                zoneID: zone.id,
                zoneName: zone.name,
                kind: "cache_purge_files",
                title: "按 URL 清除缓存",
                detail: "\(zone.name)：已提交 \(files.count) 个 URL 的清缓存请求。缓存清除不可恢复。",
                reversible: false
            )
            showToast("已提交 \(files.count) 个 URL 的清缓存请求")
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

// MARK: - Workers Secrets

@MainActor
final class SecretsViewModel: ObservableObject {
    @Published var secrets: [CFSecret] = []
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
        errorMessage = nil
        defer { isLoading = false }
        do {
            secrets = try await api.fetchSecrets(accountID: accountID, scriptName: scriptName)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func save(name: String, text: String) async -> Bool {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = "变量名不能为空"
            return false
        }
        do {
            try await api.putSecret(
                accountID: accountID,
                scriptName: scriptName,
                draft: CFSecretDraft(name: name, text: text)
            )
            await load()
            showToast("变量已保存（值不会回显）")
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func delete(_ secret: CFSecret) async {
        do {
            try await api.deleteSecret(accountID: accountID, scriptName: scriptName, name: secret.name)
            secrets.removeAll { $0.name == secret.name }
            showToast("变量已删除")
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

// MARK: - KV 命名空间

@MainActor
final class KVViewModel: ObservableObject {
    @Published var accounts: [CFAccountInfo] = []
    @Published var selectedAccountID: String?
    @Published var namespaces: [CFKVNamespace] = []
    @Published var keys: [CFKVKey] = []
    @Published var nextKeysCursor: String?
    @Published var isLoadingKeys = false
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
        errorMessage = nil
        defer { isLoading = false }
        do {
            if accounts.isEmpty {
                accounts = try await api.fetchAccounts()
                if selectedAccountID == nil || !accounts.contains(where: { $0.id == selectedAccountID }) {
                    selectedAccountID = accounts.first?.id
                }
            }
            guard let accountID = selectedAccountID else {
                namespaces = []
                return
            }
            namespaces = try await api.fetchKVNamespaces(accountID: accountID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func switchAccount(_ id: String) async {
        selectedAccountID = id
        namespaces = []
        keys = []
        await load()
    }

    func createNamespace(_ title: String) async {
        guard let accountID = selectedAccountID else { return }
        do {
            _ = try await api.createKVNamespace(accountID: accountID, title: title)
            await load()
            showToast("命名空间已创建")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteNamespace(_ ns: CFKVNamespace) async {
        guard let accountID = selectedAccountID else { return }
        do {
            try await api.deleteKVNamespace(accountID: accountID, namespaceID: ns.id)
            namespaces.removeAll { $0.id == ns.id }
            api.recordHistory(
                kind: "kv_namespace_delete",
                title: "删除 KV 命名空间",
                detail: "已删除命名空间「\(ns.title)」。命名空间及其键值不可恢复。",
                reversible: false
            )
            showToast("命名空间已删除")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadKeys(namespaceID: String) async {
        guard let accountID = selectedAccountID, !isLoadingKeys else { return }
        isLoadingKeys = true
        defer { isLoadingKeys = false }
        do {
            let page = try await api.fetchKVKeysPage(accountID: accountID, namespaceID: namespaceID)
            keys = page.keys
            nextKeysCursor = page.nextCursor
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadMoreKeys(namespaceID: String) async {
        guard let accountID = selectedAccountID,
              let cursor = nextKeysCursor,
              !isLoadingKeys else { return }
        isLoadingKeys = true
        defer { isLoadingKeys = false }
        do {
            let page = try await api.fetchKVKeysPage(
                accountID: accountID,
                namespaceID: namespaceID,
                cursor: cursor
            )
            let existing = Set(keys.map { $0.name })
            keys.append(contentsOf: page.keys.filter { !existing.contains($0.name) })
            nextKeysCursor = page.nextCursor
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func putValue(namespaceID: String, key: String, value: String) async -> Bool {
        guard let accountID = selectedAccountID else { return false }
        do {
            try await api.putKVValue(accountID: accountID, namespaceID: namespaceID, key: key, value: value)
            await loadKeys(namespaceID: namespaceID)
            showToast("键值已写入")
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func deleteValue(namespaceID: String, key: String) async {
        guard let accountID = selectedAccountID else { return }
        let namespaceTitle = namespaces.first { $0.id == namespaceID }?.title ?? namespaceID
        do {
            try await api.deleteKVValue(accountID: accountID, namespaceID: namespaceID, key: key)
            keys.removeAll { $0.name == key }
            api.recordHistory(
                kind: "kv_key_delete",
                title: "删除 KV 键",
                detail: "已删除命名空间「\(namespaceTitle)」中的键「\(key)」。键值不可恢复，历史中不保存值。",
                reversible: false
            )
            showToast("键值已删除")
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
