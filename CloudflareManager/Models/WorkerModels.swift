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
    var bindings: [CFWorkerBinding]?
    let logpush: Bool?
    let observability: CFWorkerObservability?

    enum CodingKeys: String, CodingKey {
        case compatibilityDate = "compatibility_date"
        case compatibilityFlags = "compatibility_flags"
        case usageModel = "usage_model"
        case bindings, logpush, observability
    }
}

/// Workers 绑定。保留接口返回的全部字段，保存源码或改绑定时不丢未知配置。
struct CFWorkerBinding: Codable, Identifiable, Equatable {
    var fields: [String: CFJSONValue]

    init(fields: [String: CFJSONValue]) {
        self.fields = fields
    }

    init(name: String, type: String, extra: [String: CFJSONValue] = [:]) {
        var values = extra
        values["name"] = .string(name)
        values["type"] = .string(type)
        self.fields = values
    }

    init(from decoder: Decoder) throws {
        fields = try [String: CFJSONValue](from: decoder)
    }

    func encode(to encoder: Encoder) throws {
        try fields.encode(to: encoder)
    }

    var id: String { "\(type)|\(name)" }
    var name: String { fields["name"]?.stringValue ?? "" }
    var type: String { fields["type"]?.stringValue ?? "" }
    var text: String? { fields["text"]?.stringValue }

    func value(for key: String) -> String? {
        fields[key]?.stringValue
    }

    mutating func setValue(_ value: String?, for key: String) {
        if let value = value, !value.isEmpty {
            fields[key] = .string(value)
        } else {
            fields.removeValue(forKey: key)
        }
    }

    var typeLabel: String {
        switch type {
        case "plain_text": return "普通变量"
        case "secret_text": return "Secret"
        case "kv_namespace": return "KV 命名空间"
        case "r2_bucket": return "R2 存储桶"
        case "d1": return "D1 数据库"
        case "service": return "Service 绑定"
        case "queue": return "Queue 队列"
        case "durable_object_namespace": return "Durable Object"
        case "analytics_engine": return "Analytics Engine"
        case "ai": return "Workers AI"
        case "vectorize": return "Vectorize"
        case "hyperdrive": return "Hyperdrive"
        case "browser": return "Browser Rendering"
        case "assets": return "静态资源"
        case "workflow": return "Workflow"
        default: return type.isEmpty ? "未知类型" : type
        }
    }

    var targetSummary: String {
        switch type {
        case "plain_text":
            return text ?? "（空）"
        case "secret_text":
            return "值已隐藏，只可覆盖写入"
        case "kv_namespace":
            return value(for: "namespace_id") ?? "未返回命名空间 ID"
        case "r2_bucket":
            return value(for: "bucket_name") ?? "未返回存储桶"
        case "d1":
            return value(for: "database_id") ?? value(for: "id") ?? "未返回数据库 ID"
        case "service":
            let environment = value(for: "environment")
            let service = value(for: "service") ?? "未返回目标 Worker"
            return environment.map { "\(service)（\($0)）" } ?? service
        case "queue":
            return value(for: "queue_name") ?? "未返回队列"
        case "durable_object_namespace":
            let className = value(for: "class_name") ?? "未返回类名"
            if let scriptName = value(for: "script_name") {
                return "\(className) · \(scriptName)"
            }
            return className
        case "analytics_engine":
            return value(for: "dataset") ?? "未返回数据集"
        default:
            let keys = fields.keys.filter { $0 != "name" && $0 != "type" }.sorted()
            if keys.isEmpty { return "无附加配置" }
            return keys.map { "\($0)：\(fields[$0]?.displayValue ?? "")" }.joined(separator: "，")
        }
    }

    var isEditable: Bool {
        [
            "plain_text", "secret_text", "kv_namespace", "r2_bucket", "d1",
            "service", "queue", "durable_object_namespace", "analytics_engine"
        ].contains(type)
    }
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
