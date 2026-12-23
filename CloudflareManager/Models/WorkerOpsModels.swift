import Foundation

// MARK: - 灵活 JSON（保留 Cloudflare 返回的未知字段，避免保存时丢配置）

enum CFJSONValue: Codable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: CFJSONValue])
    case array([CFJSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([String: CFJSONValue].self) {
            self = .object(value)
        } else if let value = try? container.decode([CFJSONValue].self) {
            self = .array(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "未知 JSON 值")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }

    var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var displayValue: String {
        switch self {
        case .string(let value): return value
        case .number(let value):
            return value.truncatingRemainder(dividingBy: 1) == 0
                ? String(Int(value)) : String(value)
        case .bool(let value): return value ? "true" : "false"
        case .object, .array: return "（复杂配置）"
        case .null: return "null"
        }
    }
}

// MARK: - Workers 自定义域名

struct CFWorkerDomain: Codable, Identifiable {
    let id: String?
    let certID: String?
    let enabled: Bool?
    let environment: String?
    let hostname: String?
    let service: String?
    let zoneID: String?
    let zoneName: String?

    enum CodingKeys: String, CodingKey {
        case id, enabled, environment, hostname, service
        case certID = "cert_id"
        case zoneID = "zone_id"
        case zoneName = "zone_name"
    }

    var uid: String { id ?? hostname ?? "" }
}

struct CFWorkerDomainDraft: Encodable {
    let zoneID: String
    let zoneName: String
    let hostname: String
    let service: String
    let environment: String

    enum CodingKeys: String, CodingKey {
        case hostname, service, environment
        case zoneID = "zone_id"
        case zoneName = "zone_name"
    }
}

// MARK: - Workers 版本与部署

struct CFWorkerVersionsResult: Codable {
    let items: [CFWorkerVersion]?
}

struct CFWorkerVersion: Codable, Identifiable {
    let versionID: String?
    let number: Double?
    let metadata: CFWorkerVersionMetadata?

    enum CodingKeys: String, CodingKey {
        case number, metadata
        case versionID = "id"
    }

    var id: String { versionID ?? "version-\(number ?? 0)" }
    var numberText: String {
        guard let number = number else { return "未知版本" }
        return "版本 \(Int(number))"
    }
}

struct CFWorkerVersionMetadata: Codable {
    let createdOn: String?
    let modifiedOn: String?
    let source: String?
    let hasPreview: Bool?

    enum CodingKeys: String, CodingKey {
        case source, hasPreview
        case createdOn = "created_on"
        case modifiedOn = "modified_on"
    }
}

struct CFWorkerDeploymentsResult: Codable {
    let deployments: [CFWorkerDeployment]?
}

struct CFWorkerDeployment: Codable, Identifiable {
    let deploymentID: String?
    let createdOn: String?
    let source: String?
    let strategy: String?
    let versions: [CFDeploymentVersion]?
    let annotations: CFDeploymentAnnotations?

    enum CodingKeys: String, CodingKey {
        case source, strategy, versions, annotations
        case deploymentID = "id"
        case createdOn = "created_on"
    }

    var id: String { deploymentID ?? createdOn ?? UUID().uuidString }
}

struct CFDeploymentVersion: Codable {
    let versionID: String?
    let percentage: Double?

    enum CodingKeys: String, CodingKey {
        case percentage
        case versionID = "version_id"
    }
}

struct CFDeploymentAnnotations: Codable {
    let message: String?
    let triggeredBy: String?

    enum CodingKeys: String, CodingKey {
        case message = "workers/message"
        case triggeredBy = "workers/triggered_by"
    }
}

struct CFDeploymentCreate: Encodable {
    let strategy: String
    let versions: [CFDeploymentVersionCreate]
    let annotations: CFDeploymentAnnotationsCreate?
}

struct CFDeploymentVersionCreate: Encodable {
    let versionID: String
    let percentage: Double

    enum CodingKeys: String, CodingKey {
        case percentage
        case versionID = "version_id"
    }
}

struct CFDeploymentAnnotationsCreate: Encodable {
    let message: String
    let triggeredBy: String

    enum CodingKeys: String, CodingKey {
        case message = "workers/message"
        case triggeredBy = "workers/triggered_by"
    }
}

// MARK: - Workers Tail

struct CFWorkerTail: Codable, Identifiable {
    let tailID: String?
    let url: String?
    let expiresAt: String?

    enum CodingKeys: String, CodingKey {
        case url
        case tailID = "id"
        case expiresAt = "expires_at"
    }

    var id: String { tailID ?? url ?? "" }
}

struct CFWorkerTailCreate: Encodable {}

// MARK: - Workers / R2 指标

struct CFWorkerMetrics: Equatable {
    var requests: Double = 0
    var errors: Double = 0
    var subrequests: Double = 0
    var cpuP50: Double?
    var cpuP99: Double?
    var wallP50: Double?
    var wallP99: Double?

    var errorRateText: String {
        guard requests > 0 else { return "—" }
        return String(format: "%.2f%%", errors / requests * 100)
    }
}

struct CFR2Usage: Equatable {
    var objectCount: Double = 0
    var payloadSize: Double = 0
    var metadataSize: Double = 0

    var totalSize: Double { payloadSize + metadataSize }
}

// MARK: - GraphQL

struct CFGraphQLRequest: Encodable {
    let query: String
    let variables: [String: String]
}
