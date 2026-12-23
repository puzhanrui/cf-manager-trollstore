import Foundation

extension CloudflareAPI {
    private func enc(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
    }

    // MARK: - Pages

    func fetchPagesProject(accountID: String, projectName: String) async throws -> CFPagesProjectDetail {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/pages/projects/\(enc(projectName))"
        )
        return try decodeFull(try await perform(request), as: CFPagesProjectDetail.self).result
    }

    func patchPagesProject(
        accountID: String,
        projectName: String,
        patch: CFPagesProjectPatch
    ) async throws -> CFPagesProjectDetail {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/pages/projects/\(enc(projectName))",
            method: "PATCH",
            body: patch
        )
        return try decodeFull(try await perform(request), as: CFPagesProjectDetail.self).result
    }

    func fetchPagesDeployments(
        accountID: String,
        projectName: String
    ) async throws -> [CFPagesDeploymentFull] {
        try await fetchPaged(
            path: "/accounts/\(accountID)/pages/projects/\(enc(projectName))/deployments",
            perPage: 25
        )
    }

    func retryPagesDeployment(
        accountID: String,
        projectName: String,
        deploymentID: String
    ) async throws -> CFPagesDeploymentFull {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/pages/projects/\(enc(projectName))/deployments/\(enc(deploymentID))/retry",
            method: "POST"
        )
        return try decodeFull(try await perform(request), as: CFPagesDeploymentFull.self).result
    }

    func rollbackPagesDeployment(
        accountID: String,
        projectName: String,
        deploymentID: String
    ) async throws -> CFPagesDeploymentFull {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/pages/projects/\(enc(projectName))/deployments/\(enc(deploymentID))/rollback",
            method: "POST"
        )
        return try decodeFull(try await perform(request), as: CFPagesDeploymentFull.self).result
    }

    func fetchPagesDomains(accountID: String, projectName: String) async throws -> [CFPagesDomain] {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/pages/projects/\(enc(projectName))/domains"
        )
        return try decodeFull(try await perform(request), as: [CFPagesDomain].self).result
    }

    func addPagesDomain(
        accountID: String,
        projectName: String,
        domain: String
    ) async throws -> CFPagesDomain {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/pages/projects/\(enc(projectName))/domains",
            method: "POST",
            body: CFPagesDomainCreate(name: domain)
        )
        return try decodeFull(try await perform(request), as: CFPagesDomain.self).result
    }

    func deletePagesDomain(accountID: String, projectName: String, domain: String) async throws {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/pages/projects/\(enc(projectName))/domains/\(enc(domain))",
            method: "DELETE"
        )
        try validateOnly(try await perform(request))
    }

    // MARK: - R2 桶

    func createR2Bucket(accountID: String, draft: CFR2BucketCreate) async throws -> CFR2Bucket {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/r2/buckets",
            method: "POST",
            body: draft
        )
        return try decodeFull(try await perform(request), as: CFR2Bucket.self).result
    }

    func fetchR2Bucket(accountID: String, bucketName: String) async throws -> CFR2Bucket {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/r2/buckets/\(enc(bucketName))"
        )
        return try decodeFull(try await perform(request), as: CFR2Bucket.self).result
    }

    func deleteR2Bucket(accountID: String, bucketName: String) async throws {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/r2/buckets/\(enc(bucketName))",
            method: "DELETE"
        )
        try validateOnly(try await perform(request))
    }

    func fetchR2ManagedDomain(accountID: String, bucketName: String) async throws -> CFR2ManagedDomain {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/r2/buckets/\(enc(bucketName))/domains/managed"
        )
        return try decodeFull(try await perform(request), as: CFR2ManagedDomain.self).result
    }

    func updateR2ManagedDomain(
        accountID: String,
        bucketName: String,
        enabled: Bool
    ) async throws -> CFR2ManagedDomain {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/r2/buckets/\(enc(bucketName))/domains/managed",
            method: "PUT",
            body: CFR2ManagedDomainUpdate(enabled: enabled)
        )
        return try decodeFull(try await perform(request), as: CFR2ManagedDomain.self).result
    }

    func fetchR2CustomDomains(accountID: String, bucketName: String) async throws -> [CFR2CustomDomain] {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/r2/buckets/\(enc(bucketName))/domains/custom"
        )
        return try decodeFull(
            try await perform(request),
            as: CFR2CustomDomainsResult.self
        ).result.domains ?? []
    }

    func addR2CustomDomain(
        accountID: String,
        bucketName: String,
        domain: String,
        zoneID: String?
    ) async throws {
        var draft = CFR2CustomDomainCreate(domain: domain)
        draft.zoneID = (zoneID?.isEmpty == true) ? nil : zoneID
        let request = try makeRequest(
            path: "/accounts/\(accountID)/r2/buckets/\(enc(bucketName))/domains/custom",
            method: "POST",
            body: draft
        )
        try validateOnly(try await perform(request))
    }

    func deleteR2CustomDomain(accountID: String, bucketName: String, domain: String) async throws {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/r2/buckets/\(enc(bucketName))/domains/custom/\(enc(domain))",
            method: "DELETE"
        )
        try validateOnly(try await perform(request))
    }

    func fetchR2CORS(accountID: String, bucketName: String) async throws -> [CFJSONValue] {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/r2/buckets/\(enc(bucketName))/cors"
        )
        return try decodeFull(try await perform(request), as: CFR2RulesResult.self).result.rules ?? []
    }

    func updateR2CORS(accountID: String, bucketName: String, rules: [CFJSONValue]) async throws {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/r2/buckets/\(enc(bucketName))/cors",
            method: "PUT",
            body: CFR2RulesUpdate(rules: rules)
        )
        try validateOnly(try await perform(request))
    }

    func deleteR2CORS(accountID: String, bucketName: String) async throws {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/r2/buckets/\(enc(bucketName))/cors",
            method: "DELETE"
        )
        try validateOnly(try await perform(request))
    }

    func fetchR2Lifecycle(accountID: String, bucketName: String) async throws -> [CFJSONValue] {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/r2/buckets/\(enc(bucketName))/lifecycle"
        )
        return try decodeFull(try await perform(request), as: CFR2RulesResult.self).result.rules ?? []
    }

    func updateR2Lifecycle(accountID: String, bucketName: String, rules: [CFJSONValue]) async throws {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/r2/buckets/\(enc(bucketName))/lifecycle",
            method: "PUT",
            body: CFR2RulesUpdate(rules: rules)
        )
        try validateOnly(try await perform(request))
    }

    func fetchR2EventNotifications(
        accountID: String,
        bucketName: String
    ) async throws -> CFR2EventNotificationsResult {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/r2/buckets/\(enc(bucketName))/event_notifications"
        )
        return try decodeFull(
            try await perform(request),
            as: CFR2EventNotificationsResult.self
        ).result
    }

    // MARK: - Queues

    func createQueue(accountID: String, draft: CFQueueCreate) async throws -> CFQueueDetail {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/queues",
            method: "POST",
            body: draft
        )
        return try decodeFull(try await perform(request), as: CFQueueDetail.self).result
    }

    func fetchQueue(accountID: String, queueID: String) async throws -> CFQueueDetail {
        let request = try makeRequest(path: "/accounts/\(accountID)/queues/\(enc(queueID))")
        return try decodeFull(try await perform(request), as: CFQueueDetail.self).result
    }

    func updateQueue(
        accountID: String,
        queueID: String,
        settings: CFQueueSettingsPatch
    ) async throws -> CFQueueDetail {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/queues/\(enc(queueID))",
            method: "PATCH",
            body: CFQueueUpdate(settings: settings)
        )
        return try decodeFull(try await perform(request), as: CFQueueDetail.self).result
    }

    func deleteQueue(accountID: String, queueID: String) async throws {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/queues/\(enc(queueID))",
            method: "DELETE"
        )
        try validateOnly(try await perform(request))
    }

    func purgeQueue(accountID: String, queueID: String) async throws {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/queues/\(enc(queueID))/purge",
            method: "POST",
            body: CFQueuePurge(deleteMessagesPermanently: true)
        )
        try validateOnly(try await perform(request))
    }

    func fetchQueueMetrics(accountID: String, queueID: String) async throws -> CFQueueMetrics {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/queues/\(enc(queueID))/metrics"
        )
        return try decodeFull(try await perform(request), as: CFQueueMetrics.self).result
    }

    func addQueueConsumer(
        accountID: String,
        queueID: String,
        draft: CFQueueConsumerCreate
    ) async throws -> CFQueueConsumer {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/queues/\(enc(queueID))/consumers",
            method: "POST",
            body: draft
        )
        return try decodeFull(try await perform(request), as: CFQueueConsumer.self).result
    }

    func deleteQueueConsumer(accountID: String, queueID: String, consumerID: String) async throws {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/queues/\(enc(queueID))/consumers/\(enc(consumerID))",
            method: "DELETE"
        )
        try validateOnly(try await perform(request))
    }

    // MARK: - D1

    func fetchD1Databases(accountID: String) async throws -> [CFD1Database] {
        try await fetchPaged(path: "/accounts/\(accountID)/d1/database", perPage: 100)
    }

    func createD1Database(accountID: String, draft: CFD1Create) async throws -> CFD1Database {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/d1/database",
            method: "POST",
            body: draft
        )
        return try decodeFull(try await perform(request), as: CFD1Database.self).result
    }

    func fetchD1Database(accountID: String, databaseID: String) async throws -> CFD1Database {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/d1/database/\(enc(databaseID))"
        )
        return try decodeFull(try await perform(request), as: CFD1Database.self).result
    }

    func deleteD1Database(accountID: String, databaseID: String) async throws {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/d1/database/\(enc(databaseID))",
            method: "DELETE"
        )
        try validateOnly(try await perform(request))
    }

    func queryD1(
        accountID: String,
        databaseID: String,
        sql: String,
        params: [String] = []
    ) async throws -> [CFD1QueryResult] {
        var draft = CFD1QueryRequest(sql: sql)
        draft.params = params.isEmpty ? nil : params
        let request = try makeRequest(
            path: "/accounts/\(accountID)/d1/database/\(enc(databaseID))/query",
            method: "POST",
            body: draft
        )
        return try decodeFull(try await perform(request), as: [CFD1QueryResult].self).result
    }

    func d1Import(
        accountID: String,
        databaseID: String,
        draft: CFD1ImportRequest
    ) async throws -> CFD1ImportResult {
        let request = try makeRequest(
            path: "/accounts/\(accountID)/d1/database/\(enc(databaseID))/import",
            method: "POST",
            body: draft
        )
        return try decodeFull(try await perform(request), as: CFD1ImportResult.self).result
    }
}
