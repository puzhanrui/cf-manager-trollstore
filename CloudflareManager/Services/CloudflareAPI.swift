import Foundation

enum CFServiceError: LocalizedError {
    case invalidURL
    case http(status: Int, message: String)
    case cloudflare([String])
    case decode(String)
    case emptyResult

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "请求地址无效"
        case .http(let status, let message):
            return status == 0 ? "网络错误：\(message)" : "HTTP \(status)：\(message)"
        case .cloudflare(let messages):
            return messages.joined(separator: "\n")
        case .decode(let detail):
            return "数据解析失败：\(detail)"
        case .emptyResult:
            return "接口未返回有效数据，请检查凭证权限"
        }
    }
}

final class CloudflareAPI {
    enum Auth {
        case token(String)
        case globalKey(email: String, key: String)
    }

    private let auth: Auth
    private let base = "https://api.cloudflare.com/client/v4"
    private let session: URLSession

    init(auth: Auth) {
        self.auth = auth
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        self.session = URLSession(configuration: config)
    }

    // MARK: - 请求构造

    private func makeRequest(path: String, method: String = "GET", body: Encodable? = nil) throws -> URLRequest {
        guard let url = URL(string: base + path) else {
            throw CFServiceError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        switch auth {
        case .token(let token):
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        case .globalKey(let email, let key):
            request.setValue(email, forHTTPHeaderField: "X-Auth-Email")
            request.setValue(key, forHTTPHeaderField: "X-Auth-Key")
        }

        if let body = body {
            request.httpBody = try JSONEncoder().encode(body)
        }
        return request
    }

    // MARK: - 通用处理

    private func perform(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw CFServiceError.http(status: 0, message: error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw CFServiceError.http(status: 0, message: "无效的服务器响应")
        }
        guard (200...299).contains(http.statusCode) else {
            let raw = String(data: data, encoding: .utf8) ?? ""
            throw CFServiceError.http(status: http.statusCode, message: String(raw.prefix(300)))
        }
        return data
    }

    private func validate(success: Bool, errors: [CFAPIError]) throws {
        guard success, errors.isEmpty else {
            let messages = errors.map { "\($0.code): \($0.message)" }
            throw CFServiceError.cloudflare(messages.isEmpty ? ["接口返回失败，请检查凭证权限"] : messages)
        }
    }

    private func decodeFull<T: Decodable>(_ data: Data, as type: T.Type) throws -> (result: T, info: CFResultInfo?) {
        let envelope: CFEnvelope<T>
        do {
            envelope = try JSONDecoder().decode(CFEnvelope<T>.self, from: data)
        } catch {
            let raw = String(data: data, encoding: .utf8) ?? ""
            throw CFServiceError.decode("\(error.localizedDescription) | \(String(raw.prefix(200)))")
        }
        try validate(success: envelope.success, errors: envelope.errors)
        guard let result = envelope.result else {
            throw CFServiceError.emptyResult
        }
        return (result, envelope.resultInfo)
    }

    private func validateOnly(_ data: Data) throws {
        let envelope: CFEnvelope<CFEmptyResult>
        do {
            envelope = try JSONDecoder().decode(CFEnvelope<CFEmptyResult>.self, from: data)
        } catch {
            let raw = String(data: data, encoding: .utf8) ?? ""
            throw CFServiceError.decode("\(error.localizedDescription) | \(String(raw.prefix(200)))")
        }
        try validate(success: envelope.success, errors: envelope.errors)
    }

    // MARK: - 业务接口

    func fetchZones() async throws -> [CFZone] {
        let request = try makeRequest(path: "/zones?page=1&per_page=100")
        let data = try await perform(request)
        return try decodeFull(data, as: [CFZone].self).result
    }

    func verifyCredentials() async throws {
        _ = try await fetchZones()
    }

    func fetchRecords(zoneID: String) async throws -> [CFDNSRecord] {
        let request = try makeRequest(path: "/zones/\(zoneID)/dns_records?page=1&per_page=100")
        let data = try await perform(request)
        return try decodeFull(data, as: [CFDNSRecord].self).result
    }

    func createRecord(zoneID: String, draft: DNSRecordDraft) async throws -> CFDNSRecord {
        let request = try makeRequest(path: "/zones/\(zoneID)/dns_records", method: "POST", body: draft)
        let data = try await perform(request)
        return try decodeFull(data, as: CFDNSRecord.self).result
    }

    func updateRecord(zoneID: String, recordID: String, draft: DNSRecordDraft) async throws -> CFDNSRecord {
        let request = try makeRequest(
            path: "/zones/\(zoneID)/dns_records/\(recordID)",
            method: "PUT",
            body: draft
        )
        let data = try await perform(request)
        return try decodeFull(data, as: CFDNSRecord.self).result
    }

    func deleteRecord(zoneID: String, recordID: String) async throws {
        let request = try makeRequest(
            path: "/zones/\(zoneID)/dns_records/\(recordID)",
            method: "DELETE"
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    func purgeCache(zoneID: String) async throws {
        let request = try makeRequest(
            path: "/zones/\(zoneID)/purge_cache",
            method: "POST",
            body: PurgeCachePayload(purgeEverything: true)
        )
        let data = try await perform(request)
        try validateOnly(data)
    }
}
