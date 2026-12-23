import Foundation

extension CloudflareAPI {

    // MARK: - 通用 JSON 接口（复杂/未知字段原样保留）

    func fetchJSONValue(path: String) async throws -> CFJSONValue {
        let request = try makeRequest(path: path)
        let data = try await perform(request)
        return try decodeFull(data, as: CFJSONValue.self).result
    }

    func fetchJSONList(path: String, perPage: Int = 100) async throws -> [CFJSONValue] {
        try await fetchPaged(path: path, perPage: perPage)
    }

    @discardableResult
    func sendJSONValue(
        path: String,
        method: String,
        body: CFJSONValue? = nil
    ) async throws -> CFJSONValue? {
        let request = try makeRequest(path: path, method: method, body: body)
        let data = try await perform(request)
        let envelope: CFEnvelope<CFJSONValue>
        do {
            envelope = try JSONDecoder().decode(CFEnvelope<CFJSONValue>.self, from: data)
        } catch {
            // 个别接口成功时返回空 body，按成功处理。
            if data.isEmpty { return nil }
            throw CFServiceError.decode(error.localizedDescription)
        }
        try validate(success: envelope.success, errors: envelope.errors)
        return envelope.result
    }

    private func enc(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
    }

    // MARK: - Zone 详情 / Registrar

    func fetchZoneDetail(zoneID: String) async throws -> CFZoneDetail {
        let request = try makeRequest(path: "/zones/\(zoneID)")
        let data = try await perform(request)
        return try decodeFull(data, as: CFZoneDetail.self).result
    }

    func fetchRegistrarDomains(accountID: String) async throws -> [CFJSONValue] {
        do {
            return try await fetchJSONList(path: "/accounts/\(accountID)/registrar/domains")
        } catch let err as CFServiceError {
            if case .http(let status, _) = err, status == 404 {
                return try await fetchJSONList(path: "/accounts/\(accountID)/registrar/registrations")
            }
            throw err
        }
    }

    // MARK: - Email Routing

    func fetchEmailRoutingSettings(zoneID: String) async throws -> CFJSONValue {
        try await fetchJSONValue(path: "/zones/\(zoneID)/email/routing")
    }

    func fetchEmailRoutingDNS(zoneID: String) async throws -> CFJSONValue {
        try await fetchJSONValue(path: "/zones/\(zoneID)/email/routing/dns")
    }

    @discardableResult
    func enableEmailRouting(zoneID: String, zoneName: String) async throws -> CFJSONValue? {
        try await sendJSONValue(
            path: "/zones/\(zoneID)/email/routing/dns",
            method: "POST",
            body: .object(["name": .string(zoneName)])
        )
    }

    func disableEmailRouting(zoneID: String) async throws {
        try await sendJSONValue(path: "/zones/\(zoneID)/email/routing/dns", method: "DELETE")
    }

    func fetchEmailAddresses(accountID: String) async throws -> [CFJSONValue] {
        try await fetchJSONList(path: "/accounts/\(accountID)/email/routing/addresses")
    }

    @discardableResult
    func createEmailAddress(accountID: String, email: String) async throws -> CFJSONValue? {
        try await sendJSONValue(
            path: "/accounts/\(accountID)/email/routing/addresses",
            method: "POST",
            body: .object(["email": .string(email)])
        )
    }

    func deleteEmailAddress(accountID: String, addressID: String) async throws {
        try await sendJSONValue(
            path: "/accounts/\(accountID)/email/routing/addresses/\(enc(addressID))",
            method: "DELETE"
        )
    }

    func fetchEmailRules(zoneID: String) async throws -> [CFJSONValue] {
        try await fetchJSONList(path: "/zones/\(zoneID)/email/routing/rules")
    }

    @discardableResult
    func createEmailRule(zoneID: String, body: CFJSONValue) async throws -> CFJSONValue? {
        try await sendJSONValue(path: "/zones/\(zoneID)/email/routing/rules", method: "POST", body: body)
    }

    @discardableResult
    func updateEmailRule(zoneID: String, ruleID: String, body: CFJSONValue) async throws -> CFJSONValue? {
        try await sendJSONValue(
            path: "/zones/\(zoneID)/email/routing/rules/\(enc(ruleID))",
            method: "PUT",
            body: body
        )
    }

    func deleteEmailRule(zoneID: String, ruleID: String) async throws {
        try await sendJSONValue(
            path: "/zones/\(zoneID)/email/routing/rules/\(enc(ruleID))",
            method: "DELETE"
        )
    }

    func fetchEmailCatchAll(zoneID: String) async throws -> CFJSONValue {
        try await fetchJSONValue(path: "/zones/\(zoneID)/email/routing/rules/catch_all")
    }

    @discardableResult
    func updateEmailCatchAll(zoneID: String, body: CFJSONValue) async throws -> CFJSONValue? {
        try await sendJSONValue(
            path: "/zones/\(zoneID)/email/routing/rules/catch_all",
            method: "PUT",
            body: body
        )
    }

    // MARK: - Tunnel

    func fetchTunnels(accountID: String) async throws -> [CFJSONValue] {
        try await fetchJSONList(path: "/accounts/\(accountID)/cfd_tunnel?is_deleted=false")
    }

    @discardableResult
    func createTunnel(accountID: String, name: String) async throws -> CFJSONValue? {
        try await sendJSONValue(
            path: "/accounts/\(accountID)/cfd_tunnel",
            method: "POST",
            body: .object([
                "name": .string(name),
                "config_src": .string("cloudflare")
            ])
        )
    }

    func deleteTunnel(accountID: String, tunnelID: String) async throws {
        try await sendJSONValue(
            path: "/accounts/\(accountID)/cfd_tunnel/\(enc(tunnelID))?cascade=true",
            method: "DELETE"
        )
    }

    func fetchTunnelConnections(accountID: String, tunnelID: String) async throws -> [CFJSONValue] {
        let value = try await fetchJSONValue(
            path: "/accounts/\(accountID)/cfd_tunnel/\(enc(tunnelID))/connections"
        )
        return value.arrayValue ?? []
    }

    func fetchTunnelConfiguration(accountID: String, tunnelID: String) async throws -> CFJSONValue {
        try await fetchJSONValue(
            path: "/accounts/\(accountID)/cfd_tunnel/\(enc(tunnelID))/configurations"
        )
    }

    @discardableResult
    func updateTunnelConfiguration(
        accountID: String,
        tunnelID: String,
        config: CFJSONValue
    ) async throws -> CFJSONValue? {
        try await sendJSONValue(
            path: "/accounts/\(accountID)/cfd_tunnel/\(enc(tunnelID))/configurations",
            method: "PUT",
            body: .object(["config": config])
        )
    }

    func fetchTunnelRoutes(accountID: String) async throws -> [CFJSONValue] {
        try await fetchJSONList(path: "/accounts/\(accountID)/teamnet/routes")
    }

    @discardableResult
    func createTunnelRoute(
        accountID: String,
        network: String,
        tunnelID: String,
        comment: String
    ) async throws -> CFJSONValue? {
        var body: [String: CFJSONValue] = [
            "network": .string(network),
            "tunnel_id": .string(tunnelID)
        ]
        if !comment.isEmpty { body["comment"] = .string(comment) }
        return try await sendJSONValue(
            path: "/accounts/\(accountID)/teamnet/routes",
            method: "POST",
            body: .object(body)
        )
    }

    func deleteTunnelRoute(accountID: String, routeID: String) async throws {
        try await sendJSONValue(
            path: "/accounts/\(accountID)/teamnet/routes/\(enc(routeID))",
            method: "DELETE"
        )
    }

    // MARK: - Access / Zero Trust 概览

    func fetchAccessApps(accountID: String) async throws -> [CFJSONValue] {
        try await fetchJSONList(path: "/accounts/\(accountID)/access/apps")
    }

    func fetchAccessApp(accountID: String, appID: String) async throws -> CFJSONValue {
        try await fetchJSONValue(path: "/accounts/\(accountID)/access/apps/\(enc(appID))")
    }

    func fetchAccessPolicies(accountID: String, appID: String) async throws -> [CFJSONValue] {
        let value = try await fetchJSONValue(
            path: "/accounts/\(accountID)/access/apps/\(enc(appID))/policies"
        )
        return value.arrayValue ?? []
    }

    @discardableResult
    func createAccessPolicy(
        accountID: String,
        appID: String,
        body: CFJSONValue
    ) async throws -> CFJSONValue? {
        try await sendJSONValue(
            path: "/accounts/\(accountID)/access/apps/\(enc(appID))/policies",
            method: "POST",
            body: body
        )
    }

    @discardableResult
    func updateAccessPolicy(
        accountID: String,
        appID: String,
        policyID: String,
        body: CFJSONValue
    ) async throws -> CFJSONValue? {
        try await sendJSONValue(
            path: "/accounts/\(accountID)/access/apps/\(enc(appID))/policies/\(enc(policyID))",
            method: "PUT",
            body: body
        )
    }

    func deleteAccessPolicy(accountID: String, appID: String, policyID: String) async throws {
        try await sendJSONValue(
            path: "/accounts/\(accountID)/access/apps/\(enc(appID))/policies/\(enc(policyID))",
            method: "DELETE"
        )
    }

    func fetchReusableAccessPolicies(accountID: String) async throws -> [CFJSONValue] {
        let value = try await fetchJSONValue(path: "/accounts/\(accountID)/access/policies")
        return value.arrayValue ?? []
    }

    func fetchGatewayRules(accountID: String) async throws -> [CFJSONValue] {
        let value = try await fetchJSONValue(path: "/accounts/\(accountID)/gateway/rules")
        return value.arrayValue ?? []
    }

    func fetchGatewayLists(accountID: String) async throws -> [CFJSONValue] {
        let value = try await fetchJSONValue(path: "/accounts/\(accountID)/gateway/lists")
        return value.arrayValue ?? []
    }

    func fetchZeroTrustDevices(accountID: String) async throws -> [CFJSONValue] {
        do {
            let value = try await fetchJSONValue(path: "/accounts/\(accountID)/devices/registrations")
            return value.arrayValue ?? []
        } catch let err as CFServiceError {
            if case .http(let status, _) = err, status == 404 {
                let value = try await fetchJSONValue(path: "/accounts/\(accountID)/devices")
                return value.arrayValue ?? []
            }
            throw err
        }
    }

    func fetchAccessOrganization(accountID: String) async throws -> CFJSONValue {
        try await fetchJSONValue(path: "/accounts/\(accountID)/access/organizations")
    }

    // MARK: - 现代规则 Rulesets

    /// 入口规则集不存在时返回 nil（该阶段尚未配置）。
    func fetchPhaseEntrypoint(zoneID: String, phase: String) async throws -> CFJSONValue? {
        do {
            return try await fetchJSONValue(
                path: "/zones/\(zoneID)/rulesets/phases/\(phase)/entrypoint"
            )
        } catch let err as CFServiceError {
            if case .http(let status, _) = err, status == 404 {
                return nil
            }
            if case .cloudflare(let messages) = err,
               messages.contains(where: {
                   let lower = $0.lowercased()
                   return lower.contains("could not find") || lower.contains("not found")
               }) {
                return nil
            }
            throw err
        }
    }

    @discardableResult
    func createPhaseRule(
        zoneID: String,
        phase: String,
        rulesetID: String?,
        rule: CFJSONValue
    ) async throws -> CFJSONValue? {
        if let rulesetID = rulesetID, !rulesetID.isEmpty {
            return try await sendJSONValue(
                path: "/zones/\(zoneID)/rulesets/\(enc(rulesetID))/rules",
                method: "POST",
                body: rule
            )
        }
        return try await sendJSONValue(
            path: "/zones/\(zoneID)/rulesets",
            method: "POST",
            body: .object([
                "name": .string("default"),
                "kind": .string("zone"),
                "phase": .string(phase),
                "rules": .array([rule])
            ])
        )
    }

    @discardableResult
    func updatePhaseRule(
        zoneID: String,
        rulesetID: String,
        ruleID: String,
        rule: CFJSONValue
    ) async throws -> CFJSONValue? {
        try await sendJSONValue(
            path: "/zones/\(zoneID)/rulesets/\(enc(rulesetID))/rules/\(enc(ruleID))",
            method: "PATCH",
            body: rule
        )
    }

    func deletePhaseRule(zoneID: String, rulesetID: String, ruleID: String) async throws {
        try await sendJSONValue(
            path: "/zones/\(zoneID)/rulesets/\(enc(rulesetID))/rules/\(enc(ruleID))",
            method: "DELETE"
        )
    }

    /// 整体回写规则集（用于排序）；调用方须保留每条规则的未知字段。
    @discardableResult
    func updateZoneRuleset(
        zoneID: String,
        rulesetID: String,
        body: CFJSONValue
    ) async throws -> CFJSONValue? {
        try await sendJSONValue(
            path: "/zones/\(zoneID)/rulesets/\(enc(rulesetID))",
            method: "PUT",
            body: body
        )
    }

    // MARK: - IP 列表

    func fetchRuleLists(accountID: String) async throws -> [CFJSONValue] {
        let value = try await fetchJSONValue(path: "/accounts/\(accountID)/rules/lists")
        return value.arrayValue ?? []
    }

    @discardableResult
    func createRuleList(
        accountID: String,
        name: String,
        kind: String,
        description: String
    ) async throws -> CFJSONValue? {
        var body: [String: CFJSONValue] = [
            "name": .string(name),
            "kind": .string(kind)
        ]
        if !description.isEmpty { body["description"] = .string(description) }
        return try await sendJSONValue(
            path: "/accounts/\(accountID)/rules/lists",
            method: "POST",
            body: .object(body)
        )
    }

    @discardableResult
    func updateRuleList(
        accountID: String,
        listID: String,
        name: String,
        description: String
    ) async throws -> CFJSONValue? {
        try await sendJSONValue(
            path: "/accounts/\(accountID)/rules/lists/\(enc(listID))",
            method: "PUT",
            body: .object([
                "name": .string(name),
                "description": .string(description)
            ])
        )
    }

    func deleteRuleList(accountID: String, listID: String) async throws {
        try await sendJSONValue(
            path: "/accounts/\(accountID)/rules/lists/\(enc(listID))",
            method: "DELETE"
        )
    }

    func fetchRuleListItems(accountID: String, listID: String) async throws -> [CFJSONValue] {
        var all: [CFJSONValue] = []
        var cursor: String?
        var seen: Set<String> = []
        while true {
            var path = "/accounts/\(accountID)/rules/lists/\(enc(listID))/items?per_page=500"
            if let cursor = cursor, !cursor.isEmpty {
                let encoded = cursor.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? cursor
                path += "&cursor=\(encoded)"
            }
            let request = try makeRequest(path: path)
            let data = try await perform(request)
            let decoded = try decodeFull(data, as: [CFJSONValue].self)
            all.append(contentsOf: decoded.result)
            guard let next = decoded.info?.cursor,
                  !next.isEmpty, next != cursor, !seen.contains(next) else {
                break
            }
            seen.insert(next)
            cursor = next
            if seen.count >= 200 { break }
        }
        return all
    }

    @discardableResult
    func createRuleListItems(
        accountID: String,
        listID: String,
        items: [CFJSONValue]
    ) async throws -> CFJSONValue? {
        try await sendJSONValue(
            path: "/accounts/\(accountID)/rules/lists/\(enc(listID))/items",
            method: "POST",
            body: .array(items)
        )
    }

    @discardableResult
    func deleteRuleListItems(
        accountID: String,
        listID: String,
        itemIDs: [String]
    ) async throws -> CFJSONValue? {
        try await sendJSONValue(
            path: "/accounts/\(accountID)/rules/lists/\(enc(listID))/items",
            method: "DELETE",
            body: .object([
                "items": .array(itemIDs.map { .object(["id": .string($0)]) })
            ])
        )
    }

    // MARK: - Turnstile

    func fetchTurnstileWidgets(accountID: String) async throws -> [CFJSONValue] {
        try await fetchJSONList(path: "/accounts/\(accountID)/challenges/widgets")
    }

    @discardableResult
    func createTurnstileWidget(accountID: String, body: CFJSONValue) async throws -> CFJSONValue? {
        try await sendJSONValue(
            path: "/accounts/\(accountID)/challenges/widgets",
            method: "POST",
            body: body
        )
    }

    @discardableResult
    func updateTurnstileWidget(
        accountID: String,
        sitekey: String,
        body: CFJSONValue
    ) async throws -> CFJSONValue? {
        try await sendJSONValue(
            path: "/accounts/\(accountID)/challenges/widgets/\(enc(sitekey))",
            method: "PUT",
            body: body
        )
    }

    func deleteTurnstileWidget(accountID: String, sitekey: String) async throws {
        try await sendJSONValue(
            path: "/accounts/\(accountID)/challenges/widgets/\(enc(sitekey))",
            method: "DELETE"
        )
    }

    @discardableResult
    func rotateTurnstileSecret(
        accountID: String,
        sitekey: String,
        invalidateImmediately: Bool
    ) async throws -> CFJSONValue? {
        try await sendJSONValue(
            path: "/accounts/\(accountID)/challenges/widgets/\(enc(sitekey))/rotate_secret",
            method: "POST",
            body: .object(["invalidate_immediately": .bool(invalidateImmediately)])
        )
    }

    // MARK: - 审计日志

    func fetchAuditLogs(
        accountID: String,
        page: Int,
        perPage: Int = 50,
        actorEmail: String = "",
        actionType: String = ""
    ) async throws -> [CFAuditLog] {
        var path = "/accounts/\(accountID)/audit_logs?page=\(page)&per_page=\(perPage)"
        let email = actorEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        if !email.isEmpty {
            let encoded = email.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? email
            path += "&actor.email=\(encoded)"
        }
        let action = actionType.trimmingCharacters(in: .whitespacesAndNewlines)
        if !action.isEmpty {
            let encoded = action.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? action
            path += "&action.type=\(encoded)"
        }
        let request = try makeRequest(path: path)
        let data = try await perform(request)
        return try decodeFull(data, as: [CFAuditLog].self).result
    }
}
