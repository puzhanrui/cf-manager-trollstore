import Foundation

// MARK: - API 响应封装

struct CFEnvelope<T: Decodable>: Decodable {
    let success: Bool
    let errors: [CFAPIError]
    let result: T?
    let resultInfo: CFResultInfo?

    enum CodingKeys: String, CodingKey {
        case success, errors, result
        case resultInfo = "result_info"
    }
}

struct CFResultInfo: Decodable {
    let page: Int?
    let perPage: Int?
    let count: Int?
    let totalCount: Int?
    let totalPages: Int?
    let cursor: String?

    enum CodingKeys: String, CodingKey {
        case page
        case perPage = "per_page"
        case count
        case totalCount = "total_count"
        case totalPages = "total_pages"
        case cursor
    }
}

struct CFAPIError: Decodable {
    let code: Int
    let message: String
}

struct CFEmptyResult: Decodable {}

// MARK: - Zone

struct CFZone: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let status: String
    let paused: Bool
}

// MARK: - DNS 记录

struct CFDNSRecord: Codable, Identifiable, Hashable {
    let id: String
    var type: String
    var name: String
    var content: String
    var ttl: Int
    var proxied: Bool?
    var priority: Int?
    let zoneID: String?
    let modifiedOn: String?

    enum CodingKeys: String, CodingKey {
        case id, type, name, content, ttl, proxied, priority
        case zoneID = "zone_id"
        case modifiedOn = "modified_on"
    }
}

// MARK: - 提交用的表单数据

struct DNSRecordDraft: Encodable {
    let type: String
    let name: String
    let content: String
    let ttl: Int
    let proxied: Bool?
    let priority: Int?

    enum CodingKeys: String, CodingKey {
        case type, name, content, ttl, proxied, priority
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(type, forKey: .type)
        try container.encode(name, forKey: .name)
        try container.encode(content, forKey: .content)
        try container.encode(ttl, forKey: .ttl)
        try container.encodeIfPresent(proxied, forKey: .proxied)
        try container.encodeIfPresent(priority, forKey: .priority)
    }
}

struct PurgeCachePayload: Encodable {
    let purgeEverything: Bool

    enum CodingKeys: String, CodingKey {
        case purgeEverything = "purge_everything"
    }
}
