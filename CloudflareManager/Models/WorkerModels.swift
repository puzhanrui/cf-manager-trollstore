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
