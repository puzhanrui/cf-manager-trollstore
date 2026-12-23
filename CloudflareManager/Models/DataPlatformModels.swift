import Foundation

// MARK: - CFJSONValue 辅助（类型定义在 WorkerOpsModels）

extension CFJSONValue {
    var displayText: String {
        switch self {
        case .null: return "NULL"
        case .bool(let value): return value ? "true" : "false"
        case .number(let value):
            if value == value.rounded() && abs(value) < 9_007_199_254_740_992 {
                return String(Int64(value))
            }
            return String(value)
        case .string(let value): return value
        case .array, .object:
            if let data = try? JSONEncoder().encode(self),
               let text = String(data: data, encoding: .utf8) {
                return text
            }
            return "—"
        }
    }

    var objectValue: [String: CFJSONValue]? {
        if case .object(let value) = self { return value }
        return nil
    }

    var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    var numberValue: Double? {
        if case .number(let value) = self { return value }
        return nil
    }

    var arrayValue: [CFJSONValue]? {
        if case .array(let value) = self { return value }
        return nil
    }
}

// MARK: - Pages

struct CFPagesProjectDetail: Codable {
    let id: String?
    let name: String?
    let subdomain: String?
    let domains: [String]?
    let productionBranch: String?
    let createdOn: String?
    let buildConfig: CFPagesBuildConfig?
    let deploymentConfigs: CFPagesDeploymentConfigs?
    let latestDeployment: CFPagesDeploymentFull?
    let canonicalDeployment: CFPagesDeploymentFull?
    let source: CFPagesSource?

    enum CodingKeys: String, CodingKey {
        case id, name, subdomain, domains, source
        case productionBranch = "production_branch"
        case createdOn = "created_on"
        case buildConfig = "build_config"
        case deploymentConfigs = "deployment_configs"
        case latestDeployment = "latest_deployment"
        case canonicalDeployment = "canonical_deployment"
    }

    var displayName: String { name ?? "未命名项目" }
}

struct CFPagesSource: Codable {
    let type: String?
    let config: CFPagesSourceConfig?
}

struct CFPagesSourceConfig: Codable {
    let owner: String?
    let repoName: String?
    let productionBranch: String?
    let deploymentsEnabled: Bool?
    let productionDeploymentsEnabled: Bool?
    let previewDeploymentSetting: String?

    enum CodingKeys: String, CodingKey {
        case owner
        case repoName = "repo_name"
        case productionBranch = "production_branch"
        case deploymentsEnabled = "deployments_enabled"
        case productionDeploymentsEnabled = "production_deployments_enabled"
        case previewDeploymentSetting = "preview_deployment_setting"
    }
}

struct CFPagesBuildConfig: Codable {
    let buildCommand: String?
    let destinationDir: String?
    let rootDir: String?
    let webAnalyticsTag: String?
    let webAnalyticsToken: String?

    enum CodingKeys: String, CodingKey {
        case buildCommand = "build_command"
        case destinationDir = "destination_dir"
        case rootDir = "root_dir"
        case webAnalyticsTag = "web_analytics_tag"
        case webAnalyticsToken = "web_analytics_token"
    }
}

struct CFPagesDeploymentConfigs: Codable {
    let production: CFPagesEnvConfig?
    let preview: CFPagesEnvConfig?
}

struct CFPagesEnvConfig: Codable {
    let envVars: [String: CFPagesEnvVar]?
    let compatibilityDate: String?
    let compatibilityFlags: [String]?

    enum CodingKeys: String, CodingKey {
        case envVars = "env_vars"
        case compatibilityDate = "compatibility_date"
        case compatibilityFlags = "compatibility_flags"
    }
}

struct CFPagesEnvVar: Codable {
    let type: String?
    let value: String?

    var isSecret: Bool { (type ?? "").contains("secret") }
}

struct CFPagesDeploymentFull: Codable, Identifiable {
    let id: String?
    let shortID: String?
    let environment: String?
    let url: String?
    let createdOn: String?
    let modifiedOn: String?
    let latestStage: CFPagesStage?
    let stages: [CFPagesStage]?
    let deploymentTrigger: CFPagesTrigger?
    let isSkipped: Bool?

    enum CodingKeys: String, CodingKey {
        case id, environment, url, stages
        case shortID = "short_id"
        case createdOn = "created_on"
        case modifiedOn = "modified_on"
        case latestStage = "latest_stage"
        case deploymentTrigger = "deployment_trigger"
        case isSkipped = "is_skipped"
    }

    var uid: String { id ?? shortID ?? createdOn ?? "" }
    var statusText: String {
        if isSkipped == true { return "已跳过" }
        return latestStage?.status ?? "未知"
    }
    var isSuccess: Bool { statusText == "success" }
    var isFailed: Bool { statusText == "failure" }
    var branchText: String? { deploymentTrigger?.metadata?.branch }
    var commitText: String? {
        guard let hash = deploymentTrigger?.metadata?.commitHash, !hash.isEmpty else { return nil }
        return String(hash.prefix(8))
    }
}

struct CFPagesStage: Codable {
    let name: String?
    let status: String?
    let startedOn: String?
    let endedOn: String?

    enum CodingKeys: String, CodingKey {
        case name, status
        case startedOn = "started_on"
        case endedOn = "ended_on"
    }
}

struct CFPagesTrigger: Codable {
    let type: String?
    let metadata: CFPagesTriggerMetadata?
}

struct CFPagesTriggerMetadata: Codable {
    let branch: String?
    let commitHash: String?
    let commitMessage: String?

    enum CodingKeys: String, CodingKey {
        case branch
        case commitHash = "commit_hash"
        case commitMessage = "commit_message"
    }
}

struct CFPagesDomain: Codable, Identifiable {
    let id: String?
    let name: String?
    let status: String?
    let createdOn: String?
    let validationData: CFPagesDomainValidation?
    let verificationData: CFPagesDomainVerification?
    let certificateAuthority: String?

    enum CodingKeys: String, CodingKey {
        case id, name, status
        case createdOn = "created_on"
        case validationData = "validation_data"
        case verificationData = "verification_data"
        case certificateAuthority = "certificate_authority"
    }

    var uid: String { id ?? name ?? "" }
    var displayName: String { name ?? "—" }
}

struct CFPagesDomainValidation: Codable {
    let status: String?
    let method: String?
}

struct CFPagesDomainVerification: Codable {
    let status: String?
    let errorMessage: String?

    enum CodingKeys: String, CodingKey {
        case status
        case errorMessage = "error_message"
    }
}

struct CFPagesDomainCreate: Encodable {
    let name: String
}

struct CFPagesProjectPatch: Encodable {
    var productionBranch: String? = nil
    var buildConfig: CFPagesBuildConfigPatch? = nil
    var deploymentConfigs: CFPagesDeploymentConfigsPatch? = nil

    enum CodingKeys: String, CodingKey {
        case productionBranch = "production_branch"
        case buildConfig = "build_config"
        case deploymentConfigs = "deployment_configs"
    }
}

struct CFPagesBuildConfigPatch: Encodable {
    var buildCommand: String?
    var destinationDir: String?
    var rootDir: String?

    enum CodingKeys: String, CodingKey {
        case buildCommand = "build_command"
        case destinationDir = "destination_dir"
        case rootDir = "root_dir"
    }
}

struct CFPagesDeploymentConfigsPatch: Encodable {
    var production: CFPagesEnvConfigPatch? = nil
    var preview: CFPagesEnvConfigPatch? = nil
}

struct CFPagesEnvConfigPatch: Encodable {
    var envVars: [String: CFPagesEnvVarPatch]? = nil

    enum CodingKeys: String, CodingKey {
        case envVars = "env_vars"
    }
}

/// env var 补丁：value 为 nil 且 delete 为 true 时编码为 null（删除该变量）。
struct CFPagesEnvVarPatch: Encodable {
    let type: String?
    let value: String?
    let isDelete: Bool

    init(type: String, value: String) {
        self.type = type
        self.value = value
        self.isDelete = false
    }

    private init(delete: Bool) {
        self.type = nil
        self.value = nil
        self.isDelete = delete
    }

    static var delete: CFPagesEnvVarPatch { CFPagesEnvVarPatch(delete: true) }

    func encode(to encoder: Encoder) throws {
        if isDelete {
            var container = encoder.singleValueContainer()
            try container.encodeNil()
            return
        }
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(type, forKey: .type)
        try container.encodeIfPresent(value, forKey: .value)
    }

    private enum CodingKeys: String, CodingKey { case type, value }
}

// MARK: - R2 桶管理

struct CFR2BucketCreate: Encodable {
    let name: String
    var locationHint: String? = nil
    var storageClass: String? = nil

    enum CodingKeys: String, CodingKey {
        case name
        case locationHint = "locationHint"
        case storageClass = "storageClass"
    }
}

struct CFR2ManagedDomain: Codable {
    let bucketID: String?
    let domain: String?
    let enabled: Bool?

    enum CodingKeys: String, CodingKey {
        case domain, enabled
        case bucketID = "bucketId"
    }
}

struct CFR2ManagedDomainUpdate: Encodable {
    let enabled: Bool
}

struct CFR2CustomDomainsResult: Codable {
    let domains: [CFR2CustomDomain]?
}

struct CFR2CustomDomain: Codable, Identifiable {
    let domain: String?
    let enabled: Bool?
    let status: CFR2CustomDomainStatus?
    let zoneID: String?
    let zoneName: String?
    let minTLS: String?

    enum CodingKeys: String, CodingKey {
        case domain, enabled, status
        case zoneID = "zoneId"
        case zoneName = "zoneName"
        case minTLS = "minTLS"
    }

    var id: String { domain ?? "" }
    var statusText: String {
        let ownership = status?.ownership ?? "—"
        let ssl = status?.ssl ?? "—"
        return "所有权 \(ownership) · SSL \(ssl)"
    }
}

struct CFR2CustomDomainStatus: Codable {
    let ownership: String?
    let ssl: String?
}

struct CFR2CustomDomainCreate: Encodable {
    let domain: String
    var zoneID: String? = nil
    var enabled: Bool = true

    enum CodingKeys: String, CodingKey {
        case domain, enabled
        case zoneID = "zoneId"
    }
}

struct CFR2RulesResult: Codable {
    let rules: [CFJSONValue]?
}

struct CFR2RulesUpdate: Encodable {
    let rules: [CFJSONValue]
}

struct CFR2EventNotificationsResult: Codable {
    let bucketName: String?
    let queues: [CFJSONValue]?

    enum CodingKeys: String, CodingKey {
        case queues
        case bucketName = "bucketName"
    }
}

// MARK: - Queues

struct CFQueueDetail: Codable {
    let queueID: String?
    let queueName: String?
    let createdOn: String?
    let modifiedOn: String?
    let settings: CFQueueSettings?
    let consumers: [CFQueueConsumer]?
    let consumersTotalCount: Int?
    let producers: [CFQueueProducer]?
    let producersTotalCount: Int?

    enum CodingKeys: String, CodingKey {
        case settings, consumers, producers
        case queueID = "queue_id"
        case queueName = "queue_name"
        case createdOn = "created_on"
        case modifiedOn = "modified_on"
        case consumersTotalCount = "consumers_total_count"
        case producersTotalCount = "producers_total_count"
    }

    var displayName: String { queueName ?? queueID ?? "—" }
}

struct CFQueueSettings: Codable {
    let deliveryDelay: Double?
    let deliveryPaused: Bool?
    let messageRetentionPeriod: Double?

    enum CodingKeys: String, CodingKey {
        case deliveryDelay = "delivery_delay"
        case deliveryPaused = "delivery_paused"
        case messageRetentionPeriod = "message_retention_period"
    }
}

struct CFQueueConsumer: Codable, Identifiable {
    let consumerID: String?
    let type: String?
    let scriptName: String?
    let queueName: String?
    let deadLetterQueue: String?
    let createdOn: String?
    let settings: CFQueueConsumerSettings?

    enum CodingKeys: String, CodingKey {
        case type, settings
        case consumerID = "consumer_id"
        case scriptName = "script_name"
        case queueName = "queue_name"
        case deadLetterQueue = "dead_letter_queue"
        case createdOn = "created_on"
    }

    var id: String { consumerID ?? "\(type ?? "")-\(scriptName ?? "")" }
    var displayName: String {
        if let scriptName = scriptName, !scriptName.isEmpty { return scriptName }
        return type ?? "消费者"
    }
}

struct CFQueueConsumerSettings: Codable {
    let batchSize: Double?
    let maxRetries: Double?
    let maxWaitTimeMs: Double?
    let maxConcurrency: Double?
    let retryDelay: Double?
    let visibilityTimeoutMs: Double?

    enum CodingKeys: String, CodingKey {
        case batchSize = "batch_size"
        case maxRetries = "max_retries"
        case maxWaitTimeMs = "max_wait_time_ms"
        case maxConcurrency = "max_concurrency"
        case retryDelay = "retry_delay"
        case visibilityTimeoutMs = "visibility_timeout_ms"
    }

    var summary: String {
        var parts: [String] = []
        if let batchSize = batchSize { parts.append("批 \(Int(batchSize))") }
        if let maxRetries = maxRetries { parts.append("重试 \(Int(maxRetries))") }
        if let maxWaitTimeMs = maxWaitTimeMs { parts.append("等待 \(Int(maxWaitTimeMs))ms") }
        if let visibilityTimeoutMs = visibilityTimeoutMs { parts.append("可见性 \(Int(visibilityTimeoutMs))ms") }
        return parts.isEmpty ? "默认设置" : parts.joined(separator: " · ")
    }
}

struct CFQueueProducer: Codable {
    let type: String?
    let script: String?
    let bucketName: String?

    enum CodingKeys: String, CodingKey {
        case type, script
        case bucketName = "bucket_name"
    }

    var displayName: String { script ?? bucketName ?? type ?? "生产者" }
    var uid: String { "\(type ?? "")-\(displayName)" }
}

struct CFQueueCreate: Encodable {
    let queueName: String
    var settings: CFQueueSettingsPatch? = nil

    enum CodingKeys: String, CodingKey {
        case settings
        case queueName = "queue_name"
    }
}

struct CFQueueSettingsPatch: Encodable {
    var deliveryDelay: Int? = nil
    var deliveryPaused: Bool? = nil
    var messageRetentionPeriod: Int? = nil

    enum CodingKeys: String, CodingKey {
        case deliveryDelay = "delivery_delay"
        case deliveryPaused = "delivery_paused"
        case messageRetentionPeriod = "message_retention_period"
    }
}

struct CFQueueUpdate: Encodable {
    let settings: CFQueueSettingsPatch
}

struct CFQueuePurge: Encodable {
    let deleteMessagesPermanently: Bool

    enum CodingKeys: String, CodingKey {
        case deleteMessagesPermanently = "delete_messages_permanently"
    }
}

struct CFQueueConsumerCreate: Encodable {
    let type: String
    let scriptName: String
    var deadLetterQueue: String? = nil
    var settings: CFQueueConsumerSettingsPatch? = nil

    enum CodingKeys: String, CodingKey {
        case type, settings
        case scriptName = "script_name"
        case deadLetterQueue = "dead_letter_queue"
    }
}

struct CFQueueConsumerSettingsPatch: Encodable {
    var batchSize: Int? = nil
    var maxRetries: Int? = nil
    var maxWaitTimeMs: Int? = nil

    enum CodingKeys: String, CodingKey {
        case batchSize = "batch_size"
        case maxRetries = "max_retries"
        case maxWaitTimeMs = "max_wait_time_ms"
    }
}

struct CFQueueMetrics: Codable {
    let backlogCount: Double?
    let backlogBytes: Double?
    let oldestMessageTimestampMs: Double?

    enum CodingKeys: String, CodingKey {
        case backlogCount = "backlog_count"
        case backlogBytes = "backlog_bytes"
        case oldestMessageTimestampMs = "oldest_message_timestamp_ms"
    }
}

// MARK: - D1

struct CFD1Database: Codable, Identifiable {
    let uuid: String?
    let name: String?
    let createdAt: String?
    let fileSize: Double?
    let numTables: Int?
    let version: String?
    let jurisdiction: String?
    let runningInRegion: String?

    enum CodingKeys: String, CodingKey {
        case uuid, name, version, jurisdiction
        case createdAt = "created_at"
        case fileSize = "file_size"
        case numTables = "num_tables"
        case runningInRegion = "running_in_region"
    }

    var id: String { uuid ?? name ?? "" }
    var displayName: String { name ?? uuid ?? "未命名数据库" }
}

struct CFD1Create: Encodable {
    let name: String
    var primaryLocationHint: String? = nil

    enum CodingKeys: String, CodingKey {
        case name
        case primaryLocationHint = "primary_location_hint"
    }
}

struct CFD1QueryRequest: Encodable {
    let sql: String
    var params: [String]? = nil
}

struct CFD1QueryResult: Codable {
    let success: Bool?
    let results: [[String: CFJSONValue]]?
    let meta: CFD1Meta?
}

struct CFD1Meta: Codable {
    let duration: Double?
    let rowsRead: Int?
    let rowsWritten: Int?
    let changes: Int?
    let lastRowID: Int?
    let sizeAfter: Double?
    let changedDB: Bool?

    enum CodingKeys: String, CodingKey {
        case duration, changes
        case rowsRead = "rows_read"
        case rowsWritten = "rows_written"
        case lastRowID = "last_row_id"
        case sizeAfter = "size_after"
        case changedDB = "changed_db"
    }
}

struct CFD1ImportRequest: Encodable {
    let action: String
    var etag: String? = nil
    var filename: String? = nil
    var currentBookmark: String? = nil

    enum CodingKeys: String, CodingKey {
        case action, etag, filename
        case currentBookmark = "current_bookmark"
    }
}

struct CFD1ImportResult: Codable {
    let uploadURL: String?
    let filename: String?
    let status: String?
    let atBookmark: String?
    let finalBookmark: String?
    let numQueries: Int?
    let error: String?

    enum CodingKeys: String, CodingKey {
        case filename, status, error
        case uploadURL = "upload_url"
        case atBookmark = "at_bookmark"
        case finalBookmark = "final_bookmark"
        case numQueries = "num_queries"
    }
}
