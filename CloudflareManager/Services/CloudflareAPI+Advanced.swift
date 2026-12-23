import Foundation

extension CloudflareAPI {

    // MARK: - 安全与应急：IP 访问规则

    func fetchIPAccessRules(zoneID: String) async throws -> [CFIPAccessRule] {
        try await fetchPaged(path: "/zones/\(zoneID)/firewall/access_rules/rules", perPage: 100)
    }

    func createIPAccessRule(zoneID: String, draft: CFIPAccessRuleDraft) async throws {
        let request = try makeRequest(
            path: "/zones/\(zoneID)/firewall/access_rules/rules",
            method: "POST",
            body: draft
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    func deleteIPAccessRule(zoneID: String, ruleID: String) async throws {
        let request = try makeRequest(
            path: "/zones/\(zoneID)/firewall/access_rules/rules/\(ruleID)",
            method: "DELETE"
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    // MARK: - 安全与应急：Zone Lockdown

    func fetchZoneLockdowns(zoneID: String) async throws -> [CFZoneLockdown] {
        let request = try makeRequest(path: "/zones/\(zoneID)/zone_lockdown")
        let data = try await perform(request)
        return try decodeFull(data, as: [CFZoneLockdown].self).result
    }

    func createZoneLockdown(zoneID: String, draft: CFZoneLockdownDraft) async throws {
        let request = try makeRequest(
            path: "/zones/\(zoneID)/zone_lockdown",
            method: "POST",
            body: draft
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    func deleteZoneLockdown(zoneID: String, lockdownID: String) async throws {
        let request = try makeRequest(
            path: "/zones/\(zoneID)/zone_lockdown/\(lockdownID)",
            method: "DELETE"
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    // MARK: - DNSSEC

    func fetchDNSSEC(zoneID: String) async throws -> CFDNSSEC {
        let request = try makeRequest(path: "/zones/\(zoneID)/dnssec")
        let data = try await perform(request)
        return try decodeFull(data, as: CFDNSSEC.self).result
    }

    func updateDNSSEC(zoneID: String, active: Bool) async throws -> CFDNSSEC {
        let request = try makeRequest(
            path: "/zones/\(zoneID)/dnssec",
            method: "PATCH",
            body: CFDNSSECUpdate(status: active ? "active" : "disabled")
        )
        let data = try await perform(request)
        return try decodeFull(data, as: CFDNSSEC.self).result
    }

    // MARK: - 通用 SSL 与证书

    func fetchUniversalSSL(zoneID: String) async throws -> CFUniversalSSL {
        let request = try makeRequest(path: "/zones/\(zoneID)/ssl/universal/settings")
        let data = try await perform(request)
        return try decodeFull(data, as: CFUniversalSSL.self).result
    }

    func updateUniversalSSL(zoneID: String, enabled: Bool) async throws -> CFUniversalSSL {
        let request = try makeRequest(
            path: "/zones/\(zoneID)/ssl/universal/settings",
            method: "PATCH",
            body: CFUniversalSSLUpdate(enabled: enabled)
        )
        let data = try await perform(request)
        return try decodeFull(data, as: CFUniversalSSL.self).result
    }

    func fetchCertificatePacks(zoneID: String) async throws -> [CFCertificatePack] {
        let request = try makeRequest(path: "/zones/\(zoneID)/ssl/certificate_packs?status=all")
        let data = try await perform(request)
        return try decodeFull(data, as: [CFCertificatePack].self).result
    }

    func fetchOriginCACertificates(zoneID: String) async throws -> [CFOriginCACertificate] {
        try await fetchPaged(path: "/certificates?zone_id=\(zoneID)", perPage: 50)
    }

    func revokeOriginCACertificate(certID: String) async throws {
        let encoded = certID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? certID
        let request = try makeRequest(
            path: "/certificates/\(encoded)",
            method: "DELETE"
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    // MARK: - 缓存规则（Cache Rules / Rulesets）

    /// 读取 http_request_cache_settings 阶段入口规则集；不存在时返回空规则集。
    func fetchCacheRuleset(zoneID: String) async throws -> CFCacheRuleset {
        let request = try makeRequest(
            path: "/zones/\(zoneID)/rulesets/phases/http_request_cache_settings/entrypoint"
        )
        let data: Data
        do {
            data = try await perform(request)
        } catch let err as CFServiceError {
            if case .http(let status, _) = err, status == 404 {
                return CFCacheRuleset(id: nil, rules: [])
            }
            if case .cloudflare(let messages) = err,
               messages.contains(where: { $0.lowercased().contains("could not find") || $0.lowercased().contains("not found") }) {
                return CFCacheRuleset(id: nil, rules: [])
            }
            throw err
        }
        return try decodeFull(data, as: CFCacheRuleset.self).result
    }

    func createCacheRule(zoneID: String, rulesetID: String?, rule: CFCacheRuleCreate) async throws {
        let request: URLRequest
        if let rulesetID = rulesetID, !rulesetID.isEmpty {
            request = try makeRequest(
                path: "/zones/\(zoneID)/rulesets/\(rulesetID)/rules",
                method: "POST",
                body: rule
            )
        } else {
            request = try makeRequest(
                path: "/zones/\(zoneID)/rulesets",
                method: "POST",
                body: CFCacheRulesetCreate(name: "default", rules: [rule])
            )
        }
        let data = try await perform(request)
        try validateOnly(data)
    }

    func deleteCacheRule(zoneID: String, rulesetID: String, ruleID: String) async throws {
        let request = try makeRequest(
            path: "/zones/\(zoneID)/rulesets/\(rulesetID)/rules/\(ruleID)",
            method: "DELETE"
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    // MARK: - Workers 生态

    func fetchPagesProjects(accountID: String) async throws -> [CFPagesProject] {
        try await fetchPaged(path: "/accounts/\(accountID)/pages/projects", perPage: 100)
    }

    func fetchR2Buckets(accountID: String) async throws -> [CFR2Bucket] {
        var all: [CFR2Bucket] = []
        var cursor: String?
        var seenCursors: Set<String> = []
        while true {
            var path = "/accounts/\(accountID)/r2/buckets?per_page=100"
            if let cursor = cursor, !cursor.isEmpty {
                let encoded = cursor.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? cursor
                path += "&cursor=\(encoded)"
            }
            let request = try makeRequest(path: path)
            let data = try await perform(request)
            let decoded = try decodeFull(data, as: CFR2BucketsResult.self)
            all.append(contentsOf: decoded.result.buckets ?? [])
            guard let next = decoded.info?.cursor,
                  !next.isEmpty,
                  next != cursor,
                  !seenCursors.contains(next) else {
                break
            }
            seenCursors.insert(next)
            cursor = next
            if seenCursors.count >= 200 { break }
        }
        return all
    }

    func fetchQueues(accountID: String) async throws -> [CFQueue] {
        try await fetchPaged(path: "/accounts/\(accountID)/queues", perPage: 100)
    }

    func fetchWorkerSchedules(accountID: String, scriptName: String) async throws -> [CFWorkerCron] {
        let encoded = scriptName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? scriptName
        let request = try makeRequest(
            path: "/accounts/\(accountID)/workers/scripts/\(encoded)/schedules"
        )
        let data = try await perform(request)
        return try decodeFull(data, as: CFWorkerSchedulesResult.self).result.schedules ?? []
    }

    func updateWorkerSchedules(accountID: String, scriptName: String, crons: [String]) async throws {
        let encoded = scriptName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? scriptName
        let request = try makeRequest(
            path: "/accounts/\(accountID)/workers/scripts/\(encoded)/schedules",
            method: "PUT",
            body: CFWorkerSchedulesUpdate(schedules: crons.map { CFWorkerCronDraft(cron: $0) })
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    // MARK: - Token 自检

    func verifyToken() async throws -> CFTokenStatus {
        let request = try makeRequest(path: "/user/tokens/verify")
        let data = try await perform(request)
        return try decodeFull(data, as: CFTokenStatus.self).result
    }
}
