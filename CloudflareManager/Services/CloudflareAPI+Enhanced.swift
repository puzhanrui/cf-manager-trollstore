import Foundation

extension CloudflareAPI {

    // MARK: - DNS 批量

    /// 批量创建 DNS 记录（逐条创建，返回成功数与失败明细）。
    func createRecords(zoneID: String, drafts: [DNSRecordDraft]) async -> DNSImportSummary {
        var summary = DNSImportSummary()
        for draft in drafts {
            do {
                _ = try await createRecord(zoneID: zoneID, draft: draft)
                summary.succeeded += 1
            } catch {
                summary.failures.append("\(draft.name) \(draft.type): \(error.localizedDescription)")
            }
        }
        return summary
    }

    /// 批量删除 DNS 记录。
    func deleteRecords(zoneID: String, ids: [String]) async -> DNSImportSummary {
        var summary = DNSImportSummary()
        for id in ids {
            do {
                try await deleteRecord(zoneID: zoneID, recordID: id)
                summary.succeeded += 1
            } catch {
                summary.failures.append("\(id): \(error.localizedDescription)")
            }
        }
        return summary
    }

    /// 按指定 URL / 缓存标签清除缓存。
    func purgeCacheFiles(zoneID: String, files: [String]) async throws {
        let request = try makeRequest(
            path: "/zones/\(zoneID)/purge_cache",
            method: "POST",
            body: PurgeCacheFilesPayload(files: files)
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    // MARK: - 域名设置

    func fetchZoneSettings(zoneID: String) async throws -> [CFZoneSetting] {
        let request = try makeRequest(path: "/zones/\(zoneID)/settings")
        let data = try await perform(request)
        return try decodeFull(data, as: [CFZoneSetting].self).result
    }

    func updateZoneSetting(zoneID: String, settingID: String, value: CFSettingValue) async throws -> CFZoneSetting {
        let request = try makeRequest(
            path: "/zones/\(zoneID)/settings/\(settingID)",
            method: "PATCH",
            body: CFSettingUpdate(value: value)
        )
        let data = try await perform(request)
        return try decodeFull(data, as: CFZoneSetting.self).result
    }

    func setZonePaused(zoneID: String, paused: Bool) async throws -> CFZone {
        let request = try makeRequest(
            path: "/zones/\(zoneID)",
            method: "PATCH",
            body: CFZonePatch(paused: paused)
        )
        let data = try await perform(request)
        return try decodeFull(data, as: CFZone.self).result
    }

    // MARK: - 防火墙规则

    func fetchFirewallRules(zoneID: String) async throws -> [CFFirewallRule] {
        try await fetchPaged(path: "/zones/\(zoneID)/firewall/rules", perPage: 100)
    }

    func createFirewallRule(zoneID: String, draft: CFFirewallRuleDraft) async throws {
        let request = try makeRequest(
            path: "/zones/\(zoneID)/firewall/rules",
            method: "POST",
            body: [draft]
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    func deleteFirewallRule(zoneID: String, ruleID: String, filterID: String) async throws {
        var request = try makeRequest(
            path: "/zones/\(zoneID)/firewall/rules/\(ruleID)",
            method: "DELETE"
        )
        // Cloudflare 删除 firewall rule 时需在 body 中带上 filter id
        request.httpBody = try JSONEncoder().encode(CFFirewallRuleDelete(id: filterID))
        let data = try await perform(request)
        try validateOnly(data)
    }

    // MARK: - Page Rules

    func fetchPageRules(zoneID: String) async throws -> [CFPageRule] {
        let request = try makeRequest(path: "/zones/\(zoneID)/pagerules")
        let data = try await perform(request)
        return try decodeFull(data, as: [CFPageRule].self).result
    }

    func createPageRule(zoneID: String, draft: CFPageRuleDraft) async throws {
        let request = try makeRequest(
            path: "/zones/\(zoneID)/pagerules",
            method: "POST",
            body: draft
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    func deletePageRule(zoneID: String, ruleID: String) async throws {
        let request = try makeRequest(
            path: "/zones/\(zoneID)/pagerules/\(ruleID)",
            method: "DELETE"
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    func setPageRuleStatus(zoneID: String, ruleID: String, active: Bool) async throws {
        let request = try makeRequest(
            path: "/zones/\(zoneID)/pagerules/\(ruleID)",
            method: "PUT",
            body: CFPageRuleStatusUpdate(status: active ? "active" : "paused")
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    // MARK: - 流量统计（最近 N 天）

    func fetchAnalytics(zoneID: String, days: Int = 7) async throws -> CFAnalyticsTotals? {
        let now = Date()
        let since = Calendar.current.date(byAdding: .day, value: -days, to: now) ?? now
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime]
        let sinceStr = fmt.string(from: since).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let untilStr = fmt.string(from: now).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let request = try makeRequest(
            path: "/zones/\(zoneID)/analytics/dashboard?since=\(sinceStr)&until=\(untilStr)"
        )
        let data = try await perform(request)
        return try decodeFull(data, as: CFAnalyticsDashboard.self).result.totals
    }

    // MARK: - Workers Secrets

    func fetchSecrets(accountID: String, scriptName: String) async throws -> [CFSecret] {
        let encoded = scriptName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? scriptName
        let request = try makeRequest(
            path: "/accounts/\(accountID)/workers/scripts/\(encoded)/secrets"
        )
        let data = try await perform(request)
        return try decodeFull(data, as: [CFSecret].self).result
    }

    func putSecret(accountID: String, scriptName: String, draft: CFSecretDraft) async throws {
        let encoded = scriptName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? scriptName
        let request = try makeRequest(
            path: "/accounts/\(accountID)/workers/scripts/\(encoded)/secrets",
            method: "PUT",
            body: draft
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    func deleteSecret(accountID: String, scriptName: String, name: String) async throws {
        let encoded = scriptName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? scriptName
        let encodedName = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
        let request = try makeRequest(
            path: "/accounts/\(accountID)/workers/scripts/\(encoded)/secrets/\(encodedName)",
            method: "DELETE"
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    // MARK: - KV 命名空间

    func fetchKVNamespaces(accountID: String) async throws -> [CFKVNamespace] {
        try await fetchPaged(path: "/accounts/\(accountID)/storage/kv/namespaces", perPage: 100)
    }

    func createKVNamespace(accountID: String, title: String) async throws -> CFKVNamespace {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/storage/kv/namespaces",
            method: "POST",
            body: CFKVNamespaceDraft(title: title)
        )
        let data = try await perform(request)
        return try decodeFull(data, as: CFKVNamespace.self).result
    }

    func deleteKVNamespace(accountID: String, namespaceID: String) async throws {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/storage/kv/namespaces/\(namespaceID)",
            method: "DELETE"
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    func fetchKVKeysPage(
        accountID: String,
        namespaceID: String,
        cursor: String? = nil
    ) async throws -> (keys: [CFKVKey], nextCursor: String?) {
        var path = "/accounts/\(accountID)/storage/kv/namespaces/\(namespaceID)/keys?limit=1000"
        if let cursor = cursor, !cursor.isEmpty {
            let encoded = cursor.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? cursor
            path += "&cursor=\(encoded)"
        }
        let request = try makeRequest(path: path)
        let data = try await perform(request)
        let decoded = try decodeFull(data, as: [CFKVKey].self)
        let next = decoded.info?.cursor
        return (decoded.result, (next?.isEmpty == false && next != cursor) ? next : nil)
    }

    func fetchKVKeys(accountID: String, namespaceID: String) async throws -> [CFKVKey] {
        var all: [CFKVKey] = []
        var cursor: String?
        var seenCursors: Set<String> = []
        while true {
            let page = try await fetchKVKeysPage(accountID: accountID, namespaceID: namespaceID, cursor: cursor)
            all.append(contentsOf: page.keys)
            guard let next = page.nextCursor, !seenCursors.contains(next) else { break }
            seenCursors.insert(next)
            cursor = next
            if seenCursors.count >= 200 { break }
        }
        return all
    }

    /// KV 的 value 接口返回纯文本，不经过 JSON envelope。
    func fetchKVValue(accountID: String, namespaceID: String, key: String) async throws -> String {
        let encoded = key.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? key
        let request = try makeRequest(
            path: "/accounts/\(accountID)/storage/kv/namespaces/\(namespaceID)/values/\(encoded)"
        )
        let data = try await perform(request)
        return String(data: data, encoding: .utf8) ?? ""
    }

    func putKVValue(accountID: String, namespaceID: String, key: String, value: String) async throws {
        let encoded = key.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? key
        var request = try makeRequest(
            path: "/accounts/\(accountID)/storage/kv/namespaces/\(namespaceID)/values/\(encoded)",
            method: "PUT"
        )
        request.setValue("text/plain", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(value.utf8)
        _ = try await perform(request)
    }

    func deleteKVValue(accountID: String, namespaceID: String, key: String) async throws {
        let encoded = key.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? key
        let request = try makeRequest(
            path: "/accounts/\(accountID)/storage/kv/namespaces/\(namespaceID)/values/\(encoded)",
            method: "DELETE"
        )
        let data = try await perform(request)
        try validateOnly(data)
    }
}

private struct PurgeCacheFilesPayload: Encodable {
    let files: [String]
}
