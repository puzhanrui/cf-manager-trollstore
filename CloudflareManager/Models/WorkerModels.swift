import Foundation

// MARK: - Cloudflare 账户

struct CFAccountInfo: Codable, Identifiable {
    let id: String
    let name: String
}

// MARK: - Workers 脚本

struct CFWorkerScript: Codable, Identifiable {
    let id: String
    let tag: String?
    let createdOn: String?
    let modifiedOn: String?
    let compatibilityDate: String?
    let usageModel: String?
    let handlers: [String]?
    let hasModules: Bool?
    let lastDeployedFrom: String?

    enum CodingKeys: String, CodingKey {
        case id, tag, handlers
        case createdOn = "created_on"
        case modifiedOn = "modified_on"
        case compatibilityDate = "compatibility_date"
        case usageModel = "usage_model"
        case hasModules = "has_modules"
        case lastDeployedFrom = "last_deployed_from"
    }

    var displayName: String { id }

    var modifiedSummary: String {
        guard let modifiedOn = modifiedOn, !modifiedOn.isEmpty else { return "未知时间" }
        return String(modifiedOn.prefix(10))
    }

    var handlersSummary: String {
        (handlers ?? []).joined(separator: ", ")
    }
}

// MARK: - Workers 脚本设置（编辑源码时需原样保留 bindings 等配置）

struct CFWorkerSettings: Codable {
    let compatibilityDate: String
    let compatibilityFlags: [String]?
    let usageModel: String?
    let bindings: [CFWorkerBinding]?
    let logpush: Bool?
    let observability: CFWorkerObservability?

    enum CodingKeys: String, CodingKey {
        case compatibilityDate = "compatibility_date"
        case compatibilityFlags = "compatibility_flags"
        case usageModel = "usage_model"
        case bindings, logpush, observability
    }
}

struct CFWorkerBinding: Codable {
    let name: String
    let type: String
    let text: String?
}

struct CFWorkerObservability: Codable {
    let enabled: Bool?
    let headSamplingRate: Double?

    enum CodingKeys: String, CodingKey {
        case enabled
        case headSamplingRate = "head_sampling_rate"
    }
}

// 上传源码时的 metadata（只带必要字段，避免破坏现有配置）
struct WorkerUploadMetadata: Encodable {
    let mainModule: String
    let compatibilityDate: String
    let compatibilityFlags: [String]?
    let bindings: [CFWorkerBinding]?

    enum CodingKeys: String, CodingKey {
        case mainModule = "main_module"
        case compatibilityDate = "compatibility_date"
        case compatibilityFlags = "compatibility_flags"
        case bindings
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(mainModule, forKey: .mainModule)
        try container.encode(compatibilityDate, forKey: .compatibilityDate)
        try container.encodeIfPresent(compatibilityFlags, forKey: .compatibilityFlags)
        try container.encodeIfPresent(bindings, forKey: .bindings)
    }
}

// MARK: - Workers 路由

struct CFWorkerRoute: Codable, Identifiable {
    let id: String
    let pattern: String
    let script: String?
    let requestLimitFailOpen: Bool?

    enum CodingKeys: String, CodingKey {
        case id, pattern, script
        case requestLimitFailOpen = "request_limit_fail_open"
    }
}

// 路由所属 zone 信息（展示用）
struct WorkerRouteScope: Identifiable {
    let zoneID: String
    let zoneName: String
    var route: CFWorkerRoute
    var id: String { route.id }
}

struct WorkerRouteDraft: Encodable {
    let pattern: String
    let script: String
}
