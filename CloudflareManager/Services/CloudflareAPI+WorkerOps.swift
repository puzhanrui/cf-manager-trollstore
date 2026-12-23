import Foundation

extension CloudflareAPI {

    private func encodedScript(_ scriptName: String) -> String {
        scriptName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? scriptName
    }

    // MARK: - 自定义域名

    func fetchWorkerDomains(accountID: String, service: String? = nil) async throws -> [CFWorkerDomain] {
        var path = "/accounts/\(accountID)/workers/domains"
        if let service = service, !service.isEmpty {
            let encoded = service.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? service
            path += "?service=\(encoded)"
        }
        let request = try makeRequest(path: path)
        let data = try await perform(request)
        return try decodeFull(data, as: [CFWorkerDomain].self).result
    }

    func attachWorkerDomain(accountID: String, draft: CFWorkerDomainDraft) async throws -> CFWorkerDomain {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/workers/domains",
            method: "PUT",
            body: draft
        )
        let data = try await perform(request)
        return try decodeFull(data, as: CFWorkerDomain.self).result
    }

    func deleteWorkerDomain(accountID: String, domainID: String) async throws {
        let encoded = domainID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? domainID
        let request = try makeRequest(
            path: "/accounts/\(accountID)/workers/domains/\(encoded)",
            method: "DELETE"
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    // MARK: - 版本与部署

    func fetchWorkerVersions(accountID: String, scriptName: String) async throws -> [CFWorkerVersion] {
        var all: [CFWorkerVersion] = []
        var page = 1
        while page <= 20 {
            let request = try makeRequest(
                path: "/accounts/\(accountID)/workers/scripts/\(encodedScript(scriptName))/versions?page=\(page)&per_page=100"
            )
            let data = try await perform(request)
            let decoded = try decodeFull(data, as: CFWorkerVersionsResult.self)
            let items = decoded.result.items ?? []
            all.append(contentsOf: items)
            if let totalPages = decoded.info?.totalPages {
                if page >= totalPages { break }
            } else if items.count < 100 {
                break
            }
            page += 1
        }
        return all
    }

    func fetchWorkerDeployments(accountID: String, scriptName: String) async throws -> [CFWorkerDeployment] {
        var all: [CFWorkerDeployment] = []
        var page = 1
        while page <= 20 {
            let request = try makeRequest(
                path: "/accounts/\(accountID)/workers/scripts/\(encodedScript(scriptName))/deployments?page=\(page)&per_page=100"
            )
            let data = try await perform(request)
            let decoded = try decodeFull(data, as: CFWorkerDeploymentsResult.self)
            let items = decoded.result.deployments ?? []
            all.append(contentsOf: items)
            if let totalPages = decoded.info?.totalPages {
                if page >= totalPages { break }
            } else if items.count < 100 {
                break
            }
            page += 1
        }
        return all
    }

    func rollbackWorker(accountID: String, scriptName: String, versionID: String) async throws {
        let body = CFDeploymentCreate(
            strategy: "percentage",
            versions: [CFDeploymentVersionCreate(versionID: versionID, percentage: 100)],
            annotations: CFDeploymentAnnotationsCreate(
                message: "CF Manager 回滚",
                triggeredBy: "cf-manager"
            )
        )
        let request = try makeRequest(
            path: "/accounts/\(accountID)/workers/scripts/\(encodedScript(scriptName))/deployments",
            method: "POST",
            body: body
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    // MARK: - Tail 实时日志

    func fetchWorkerTails(accountID: String, scriptName: String) async throws -> [CFWorkerTail] {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/workers/scripts/\(encodedScript(scriptName))/tails"
        )
        let data = try await perform(request)
        return try decodeFull(data, as: [CFWorkerTail].self).result
    }

    func createWorkerTail(accountID: String, scriptName: String) async throws -> CFWorkerTail {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/workers/scripts/\(encodedScript(scriptName))/tails",
            method: "POST",
            body: CFWorkerTailCreate()
        )
        let data = try await perform(request)
        return try decodeFull(data, as: CFWorkerTail.self).result
    }

    func deleteWorkerTail(accountID: String, scriptName: String, tailID: String) async throws {
        let encoded = tailID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? tailID
        let request = try makeRequest(
            path: "/accounts/\(accountID)/workers/scripts/\(encodedScript(scriptName))/tails/\(encoded)",
            method: "DELETE"
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    // MARK: - 新建 Worker 与绑定保存

    func createWorker(accountID: String, scriptName: String, source: String) async throws {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let settings = CFWorkerSettings(
            compatibilityDate: formatter.string(from: Date()),
            compatibilityFlags: nil,
            usageModel: nil,
            bindings: [],
            logpush: nil,
            observability: nil
        )
        try await updateWorkerSource(
            accountID: accountID,
            scriptName: scriptName,
            source: source,
            settings: settings
        )
    }

    /// 通过重新上传当前源码保存绑定。调用前已读取最新 settings，保留兼容性与未知字段。
    func updateWorkerBindings(
        accountID: String,
        scriptName: String,
        bindings: [CFWorkerBinding]
    ) async throws -> CFWorkerSettings {
        var settings = try await fetchWorkerSettings(accountID: accountID, scriptName: scriptName)
        if (settings.bindings ?? []).contains(where: { $0.type == "assets" }) {
            throw CFServiceError.cloudflare([
                "此 Worker 带静态资源绑定，手机端重新上传源码可能丢资源，已阻止修改。请用 Wrangler 修改绑定。"
            ])
        }
        let source = try await downloadWorkerSource(accountID: accountID, scriptName: scriptName)
        settings.bindings = bindings
        try await updateWorkerSource(
            accountID: accountID,
            scriptName: scriptName,
            source: source,
            settings: settings
        )
        return try await fetchWorkerSettings(accountID: accountID, scriptName: scriptName)
    }

    // MARK: - 清理向导用到的独立资源删除

    func deleteR2Bucket(accountID: String, bucketName: String) async throws {
        let encoded = bucketName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? bucketName
        let request = try makeRequest(
            path: "/accounts/\(accountID)/r2/buckets/\(encoded)",
            method: "DELETE"
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    func deleteD1Database(accountID: String, databaseID: String) async throws {
        let encoded = databaseID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? databaseID
        let request = try makeRequest(
            path: "/accounts/\(accountID)/d1/database/\(encoded)",
            method: "DELETE"
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    func deleteQueue(accountID: String, queueID: String) async throws {
        let encoded = queueID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? queueID
        let request = try makeRequest(
            path: "/accounts/\(accountID)/queues/\(encoded)",
            method: "DELETE"
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    func fetchQueuesByName(accountID: String) async throws -> [String: CFQueue] {
        let queues = try await fetchQueues(accountID: accountID)
        var result: [String: CFQueue] = [:]
        for queue in queues {
            if let name = queue.queueName {
                result[name] = queue
            }
        }
        return result
    }

    // MARK: - GraphQL 指标

    func fetchWorkerMetrics(
        accountID: String,
        scriptName: String? = nil,
        hours: Int = 24
    ) async throws -> CFWorkerMetrics {
        let end = Date()
        let start = end.addingTimeInterval(-Double(hours) * 3600)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        var variables = [
            "accountTag": accountID,
            "start": formatter.string(from: start),
            "end": formatter.string(from: end)
        ]
        let query: String
        if let scriptName = scriptName, !scriptName.isEmpty {
            variables["scriptName"] = scriptName
            query = """
            query($accountTag: String!, $start: Time!, $end: Time!, $scriptName: String!) {
              viewer { accounts(filter: {accountTag: $accountTag}) {
                workersInvocationsAdaptive(limit: 1000, filter: {
                  datetime_geq: $start, datetime_leq: $end, scriptName: $scriptName
                }) {
                  sum { requests errors subrequests }
                  quantiles { cpuTimeP50 cpuTimeP99 wallTimeP50 wallTimeP99 }
                }
              } }
            }
            """
        } else {
            query = """
            query($accountTag: String!, $start: Time!, $end: Time!) {
              viewer { accounts(filter: {accountTag: $accountTag}) {
                workersInvocationsAdaptive(limit: 1000, filter: {
                  datetime_geq: $start, datetime_leq: $end
                }) {
                  dimensions { scriptName }
                  sum { requests errors subrequests }
                  quantiles { cpuTimeP50 cpuTimeP99 wallTimeP50 wallTimeP99 }
                }
              } }
            }
            """
        }
        let root = try await performGraphQL(query: query, variables: variables)
        let rows = Self.graphQLRows(root, dataset: "workersInvocationsAdaptive")
        var metrics = CFWorkerMetrics()
        for row in rows {
            let sum = row["sum"] as? [String: Any] ?? [:]
            metrics.requests += Self.doubleValue(sum["requests"])
            metrics.errors += Self.doubleValue(sum["errors"])
            metrics.subrequests += Self.doubleValue(sum["subrequests"])
            let quantiles = row["quantiles"] as? [String: Any] ?? [:]
            metrics.cpuP50 = Self.maxOptional(metrics.cpuP50, Self.optionalDouble(quantiles["cpuTimeP50"]))
            metrics.cpuP99 = Self.maxOptional(metrics.cpuP99, Self.optionalDouble(quantiles["cpuTimeP99"]))
            metrics.wallP50 = Self.maxOptional(metrics.wallP50, Self.optionalDouble(quantiles["wallTimeP50"]))
            metrics.wallP99 = Self.maxOptional(metrics.wallP99, Self.optionalDouble(quantiles["wallTimeP99"]))
        }
        return metrics
    }

    func fetchR2Usage(accountID: String) async throws -> CFR2Usage {
        let end = Date()
        let start = end.addingTimeInterval(-24 * 3600)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        let query = """
        query($accountTag: String!, $start: Time!, $end: Time!) {
          viewer { accounts(filter: {accountTag: $accountTag}) {
            r2StorageAdaptiveGroups(limit: 1000, filter: {
              datetime_geq: $start, datetime_leq: $end
            }) {
              dimensions { bucketName }
              max { objectCount payloadSize metadataSize }
            }
          } }
        }
        """
        let root = try await performGraphQL(query: query, variables: [
            "accountTag": accountID,
            "start": formatter.string(from: start),
            "end": formatter.string(from: end)
        ])
        let rows = Self.graphQLRows(root, dataset: "r2StorageAdaptiveGroups")
        var usage = CFR2Usage()
        var seenBuckets: Set<String> = []
        for row in rows {
            let dimensions = row["dimensions"] as? [String: Any] ?? [:]
            let bucket = dimensions["bucketName"] as? String ?? ""
            // 同一桶可能有多行，取最大值而不是累加，避免重复计算。
            let maxValues = row["max"] as? [String: Any] ?? [:]
            if bucket.isEmpty || !seenBuckets.contains(bucket) {
                usage.objectCount += Self.doubleValue(maxValues["objectCount"])
                usage.payloadSize += Self.doubleValue(maxValues["payloadSize"])
                usage.metadataSize += Self.doubleValue(maxValues["metadataSize"])
                if !bucket.isEmpty { seenBuckets.insert(bucket) }
            }
        }
        return usage
    }

    private func performGraphQL(query: String, variables: [String: String]) async throws -> [String: Any] {
        let request = try makeRequest(
            path: "/graphql",
            method: "POST",
            body: CFGraphQLRequest(query: query, variables: variables)
        )
        let data = try await perform(request)
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let root = object as? [String: Any] else {
            throw CFServiceError.decode("GraphQL 返回不是有效 JSON")
        }
        if let errors = root["errors"] as? [[String: Any]], !errors.isEmpty {
            let messages = errors.compactMap { $0["message"] as? String }
            throw CFServiceError.cloudflare(
                messages.isEmpty ? ["GraphQL 查询失败，请检查 Account Analytics:Read 权限"] : messages
            )
        }
        return root
    }

    private static func graphQLRows(_ root: [String: Any], dataset: String) -> [[String: Any]] {
        guard let data = root["data"] as? [String: Any],
              let viewer = data["viewer"] as? [String: Any],
              let accounts = viewer["accounts"] as? [[String: Any]],
              let account = accounts.first,
              let rows = account[dataset] as? [[String: Any]] else {
            return []
        }
        return rows
    }

    private static func doubleValue(_ value: Any?) -> Double {
        optionalDouble(value) ?? 0
    }

    private static func optionalDouble(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let string = value as? String { return Double(string) }
        return nil
    }

    private static func maxOptional(_ current: Double?, _ next: Double?) -> Double? {
        guard let next = next else { return current }
        guard let current = current else { return next }
        return max(current, next)
    }
}
