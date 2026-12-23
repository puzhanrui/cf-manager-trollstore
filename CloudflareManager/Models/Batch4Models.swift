import Foundation

// MARK: - 第四批通用 JSON 辅助

extension CFJSONValue {
    var obj: [String: CFJSONValue] { objectValue ?? [:] }
    var arr: [CFJSONValue] { arrayValue ?? [] }

    func str(_ key: String) -> String? {
        obj[key]?.stringValue
    }

    func bool(_ key: String) -> Bool? {
        obj[key]?.boolValue
    }

    func num(_ key: String) -> Double? {
        obj[key]?.numberValue
    }

    func list(_ key: String) -> [CFJSONValue] {
        obj[key]?.arrayValue ?? []
    }

    func child(_ key: String) -> CFJSONValue? {
        obj[key]
    }

    var prettyJSON: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(self),
              let text = String(data: data, encoding: .utf8) else {
            return displayText
        }
        return text
    }

    static func parseJSON(_ text: String) -> CFJSONValue? {
        guard let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(CFJSONValue.self, from: data)
    }

    /// 去掉接口只读字段后回写，避免 PATCH/PUT 因未知只读字段被拒。
    func strippingReadOnlyKeys() -> CFJSONValue {
        let readOnly: Set<String> = [
            "id", "created_on", "modified_on", "created_at", "modified_at",
            "version", "last_updated", "ref", "sitekey", "secret"
        ]
        switch self {
        case .object(let dict):
            var out: [String: CFJSONValue] = [:]
            for (key, value) in dict where !readOnly.contains(key) {
                out[key] = value.strippingReadOnlyKeys()
            }
            return .object(out)
        case .array(let values):
            return .array(values.map { $0.strippingReadOnlyKeys() })
        default:
            return self
        }
    }
}

struct CFGenericItem: Identifiable, Equatable {
    let raw: CFJSONValue
    var id: String {
        raw.str("id") ?? raw.str("sitekey") ?? raw.str("name")
            ?? raw.str("domain") ?? raw.str("hostname") ?? raw.displayText
    }
}

// MARK: - Zone 详情与 Registrar

struct CFZoneAccountRef: Codable, Hashable {
    let id: String?
    let name: String?
}

struct CFZonePlan: Codable, Hashable {
    let name: String?
    let price: Double?
    let currency: String?
    let frequency: String?
}

struct CFZoneDetail: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let status: String?
    let paused: Bool?
    let type: String?
    let createdOn: String?
    let modifiedOn: String?
    let activatedOn: String?
    let nameServers: [String]?
    let originalNameServers: [String]?
    let originalRegistrar: String?
    let account: CFZoneAccountRef?
    let plan: CFZonePlan?

    enum CodingKeys: String, CodingKey {
        case id, name, status, paused, type, account, plan
        case createdOn = "created_on"
        case modifiedOn = "modified_on"
        case activatedOn = "activated_on"
        case nameServers = "name_servers"
        case originalNameServers = "original_name_servers"
        case originalRegistrar = "original_registrar"
    }
}

// MARK: - 审计日志

struct CFAuditActor: Codable, Hashable {
    let email: String?
    let type: String?
    let id: String?
}

struct CFAuditAction: Codable, Hashable {
    let type: String?
    let result: Bool?
}

struct CFAuditResource: Codable, Hashable {
    let type: String?
    let id: String?
}

struct CFAuditLog: Codable, Identifiable, Hashable {
    let id: String?
    let when: String?
    let actor: CFAuditActor?
    let action: CFAuditAction?
    let resource: CFAuditResource?
    let interface: String?
    let metadata: CFJSONValue?

    var uid: String { id ?? "\(when ?? "")-\(action?.type ?? "")-\(resource?.id ?? "")" }
    var whenText: String {
        guard let when = when else { return "未知时间" }
        return String(when.prefix(19)).replacingOccurrences(of: "T", with: " ")
    }
}

// MARK: - 分析

struct CFAnalyticsPoint: Identifiable, Equatable {
    let label: String
    let requests: Double
    let bytes: Double
    var id: String { label }
}

struct CFAnalyticsBreakdownItem: Identifiable, Equatable {
    let label: String
    let count: Double
    let bytes: Double
    var id: String { label }
}

struct CFZoneAnalytics: Equatable {
    var requests: Double = 0
    var bytes: Double = 0
    var cachedRequests: Double = 0
    var cachedBytes: Double = 0
    var threats: Double = 0
    var pageViews: Double = 0
    var uniques: Double = 0
    var trend: [CFAnalyticsPoint] = []
    var statuses: [CFAnalyticsBreakdownItem] = []
    var countries: [CFAnalyticsBreakdownItem] = []
    var paths: [CFAnalyticsBreakdownItem] = []
    var cacheStatuses: [CFAnalyticsBreakdownItem] = []
    var breakdownNote: String?

    var cacheHitRate: Double? {
        guard requests > 0 else { return nil }
        return cachedRequests / requests
    }
}

// MARK: - DDNS 收藏

struct CFDDNSFavorite: Codable, Identifiable, Hashable {
    let zoneID: String
    let zoneName: String
    let recordID: String
    let recordName: String
    let recordType: String
    var id: String { "\(zoneID)|\(recordID)" }
}

enum CFDDNSFavoriteStore {
    private static let key = "cf_manager_ddns_favorites"

    static func load() -> [CFDDNSFavorite] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([CFDDNSFavorite].self, from: data) else {
            return []
        }
        return decoded
    }

    static func save(_ favorites: [CFDDNSFavorite]) {
        if let data = try? JSONEncoder().encode(favorites) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
