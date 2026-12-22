import Foundation

// MARK: - 安全与应急：IP 访问规则

struct CFIPAccessRule: Codable, Identifiable {
    let id: String
    let mode: String?
    let notes: String?
    let configuration: CFIPAccessRuleConfiguration?
    let createdOn: String?
    let modifiedOn: String?

    enum CodingKeys: String, CodingKey {
        case id, mode, notes, configuration
        case createdOn = "created_on"
        case modifiedOn = "modified_on"
    }
}

struct CFIPAccessRuleConfiguration: Codable {
    let target: String?
    let value: String?
}

struct CFIPAccessRuleDraft: Encodable {
    let mode: String
    let notes: String
    let configuration: CFIPAccessRuleConfigurationDraft
}

struct CFIPAccessRuleConfigurationDraft: Encodable {
    let target: String
    let value: String
}

// MARK: - 安全与应急：Zone Lockdown

struct CFZoneLockdown: Codable, Identifiable {
    let id: String
    let description: String?
    let urls: [String]?
    let configurations: [CFZoneLockdownConfiguration]?
    let paused: Bool?
    let createdOn: String?
    let modifiedOn: String?

    enum CodingKeys: String, CodingKey {
        case id, description, urls, configurations, paused
        case createdOn = "created_on"
        case modifiedOn = "modified_on"
    }
}

struct CFZoneLockdownConfiguration: Codable {
    let target: String?
    let value: String?
}

struct CFZoneLockdownDraft: Encodable {
    let description: String
    let urls: [String]
    let configurations: [CFZoneLockdownConfigurationDraft]
    let paused: Bool
}

struct CFZoneLockdownConfigurationDraft: Encodable {
    let target: String
    let value: String
}

// MARK: - DNSSEC

struct CFDNSSEC: Codable {
    let status: String?
    let flags: Int?
    let algorithm: String?
    let publicKey: String?
    let dsRecords: [CFDSRecord]?

    enum CodingKeys: String, CodingKey {
        case status, flags, algorithm
        case publicKey = "public_key"
        case dsRecords = "ds_records"
    }
}

struct CFDSRecord: Codable {
    let keyTag: Int?
    let algorithm: Int?
    let digestType: Int?
    let digest: String?

    enum CodingKeys: String, CodingKey {
        case algorithm, digest
        case keyTag = "key_tag"
        case digestType = "digest_type"
    }

    var uid: String { "\(keyTag ?? 0)-\(algorithm ?? 0)-\(digest ?? "")" }
}

struct CFDNSSECUpdate: Encodable {
    let status: String
}

// MARK: - SSL 设置与证书

struct CFUniversalSSL: Codable {
    let enabled: Bool?
}

struct CFUniversalSSLUpdate: Encodable {
    let enabled: Bool
}

struct CFCertificatePack: Codable {
    let id: String?
    let type: String?
    let status: String?
    let hosts: [String]?
    let certificates: [CFCertificate]?
    let primaryCertificate: String?

    enum CodingKeys: String, CodingKey {
        case id, type, status, hosts, certificates
        case primaryCertificate = "primary_certificate"
    }

    var uid: String { id ?? "\(type ?? "pack")-\(hosts?.first ?? "")" }
}

struct CFCertificate: Codable {
    let id: String?
    let hosts: [String]?
    let expiresOn: String?
    let issuer: String?
    let status: String?

    enum CodingKeys: String, CodingKey {
        case id, hosts, issuer, status
        case expiresOn = "expires_on"
    }

    var uid: String { id ?? "\(hosts?.first ?? "cert")-\(expiresOn ?? "")" }
}

struct CFOriginCACertificate: Codable {
    let id: String?
    let hostnames: [String]?
    let expiresOn: String?
    let requestType: String?
    let revokedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, hostnames
        case expiresOn = "expires_on"
        case requestType = "request_type"
        case revokedAt = "revoked_at"
    }

    var uid: String { id ?? "\(hostnames?.first ?? "cert")-\(expiresOn ?? "")" }
}

// MARK: - 缓存规则（Cache Rules）

struct CFCacheRuleset: Codable {
    let id: String?
    let rules: [CFCacheRule]?
}

struct CFCacheRule: Codable, Identifiable {
    let ruleID: String?
    let description: String?
    let expression: String?
    let action: String?
    let enabled: Bool?

    enum CodingKeys: String, CodingKey {
        case description, expression, action, enabled
        case ruleID = "id"
    }

    var id: String { ruleID ?? "\(description ?? "")|\(expression ?? "")" }
}

struct CFCacheRuleCreate: Encodable {
    let action: String
    let description: String
    let expression: String
    let enabled: Bool
    let actionParameters: CFCacheRuleActionParameters

    enum CodingKeys: String, CodingKey {
        case action, description, expression, enabled
        case actionParameters = "action_parameters"
    }
}

struct CFCacheRuleActionParameters: Encodable {
    let cache: Bool?
    let edgeTTL: CFCacheTTL?
    let browserTTL: CFCacheTTL?

    enum CodingKeys: String, CodingKey {
        case cache
        case edgeTTL = "edge_ttl"
        case browserTTL = "browser_ttl"
    }
}

struct CFCacheTTL: Encodable {
    let mode: String
    let defaultValue: Int?

    enum CodingKeys: String, CodingKey {
        case mode
        case defaultValue = "default"
    }
}

struct CFCacheRulesetCreate: Encodable {
    let name: String
    let kind: String
    let phase: String
    let rules: [CFCacheRuleCreate]

    init(name: String, rules: [CFCacheRuleCreate]) {
        self.name = name
        self.kind = "zone"
        self.phase = "http_request_cache_settings"
        self.rules = rules
    }
}

// MARK: - Workers 生态：Pages

struct CFPagesProject: Codable {
    let id: String?
    let name: String?
    let subdomain: String?
    let domains: [String]?
    let latestDeployment: CFPagesDeployment?

    enum CodingKeys: String, CodingKey {
        case id, name, subdomain, domains
        case latestDeployment = "latest_deployment"
    }

    var uid: String { id ?? name ?? "" }
    var displayName: String { name ?? "未命名项目" }
}

struct CFPagesDeployment: Codable {
    let id: String?
    let environment: String?
    let url: String?
    let createdOn: String?

    enum CodingKeys: String, CodingKey {
        case id, environment, url
        case createdOn = "created_on"
    }
}

// MARK: - Workers 生态：R2

struct CFR2BucketsResult: Codable {
    let buckets: [CFR2Bucket]?
}

struct CFR2Bucket: Codable {
    let name: String?
    let creationDate: String?
    let location: String?
    let storageClass: String?

    enum CodingKeys: String, CodingKey {
        case name, location
        case creationDate = "creation_date"
        case storageClass = "storage_class"
    }

    var uid: String { name ?? "" }
    var displayName: String { name ?? "未命名存储桶" }
}

// MARK: - Workers 生态：Queues

struct CFQueue: Codable {
    let queueID: String?
    let queueName: String?
    let createdOn: String?
    let modifiedOn: String?

    enum CodingKeys: String, CodingKey {
        case queueID = "queue_id"
        case queueName = "queue_name"
        case createdOn = "created_on"
        case modifiedOn = "modified_on"
    }

    var uid: String { queueID ?? queueName ?? "" }
    var displayName: String { queueName ?? queueID ?? "—" }
}

// MARK: - Workers 生态：Cron 定时触发

struct CFWorkerSchedulesResult: Codable {
    let schedules: [CFWorkerCron]?
}

struct CFWorkerCron: Codable {
    let cron: String?
}

struct CFWorkerSchedulesUpdate: Encodable {
    let schedules: [CFWorkerCronDraft]
}

struct CFWorkerCronDraft: Encodable {
    let cron: String
}

// MARK: - Token 状态

struct CFTokenStatus: Codable {
    let id: String?
    let status: String?
    let notBefore: String?
    let expiresOn: String?

    enum CodingKeys: String, CodingKey {
        case id, status
        case notBefore = "not_before"
        case expiresOn = "expires_on"
    }
}
