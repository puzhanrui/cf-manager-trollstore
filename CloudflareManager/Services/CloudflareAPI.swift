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
    var contextAccountID = ""
    var contextAccountName = ""

    init(auth: Auth) {
        self.auth = auth
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        self.session = URLSession(configuration: config)
    }

    // MARK: - 请求构造

    func makeRequest(path: String, method: String = "GET", body: Encodable? = nil) throws -> URLRequest {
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

    func perform(_ request: URLRequest) async throws -> Data {
        let started = Date()
        let method = request.httpMethod ?? "GET"
        let endpoint = Self.sanitizedEndpoint(request.url)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            let duration = Int(Date().timeIntervalSince(started) * 1000)
            Task { @MainActor in
                RemoteLog.shared.log(
                    event: "cloudflare_request_failed",
                    level: "error",
                    durationMs: duration,
                    httpStatus: 0,
                    detail: "\(method) \(endpoint) network"
                )
            }
            throw CFServiceError.http(status: 0, message: error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw CFServiceError.http(status: 0, message: "无效的服务器响应")
        }
        let duration = Int(Date().timeIntervalSince(started) * 1000)
        guard (200...299).contains(http.statusCode) else {
            let raw = String(data: data, encoding: .utf8) ?? ""
            let code = Self.cloudflareErrorCode(from: data)
            Task { @MainActor in
                RemoteLog.shared.log(
                    event: "cloudflare_request_failed",
                    level: "error",
                    durationMs: duration,
                    httpStatus: http.statusCode,
                    errorCode: code,
                    detail: "\(method) \(endpoint)"
                )
            }
            throw CFServiceError.http(status: http.statusCode, message: String(raw.prefix(300)))
        }
        if method != "GET" {
            Task { @MainActor in
                RemoteLog.shared.log(
                    event: "cloudflare_mutation_succeeded",
                    durationMs: duration,
                    httpStatus: http.statusCode,
                    detail: "\(method) \(endpoint)"
                )
            }
        }
        return data
    }

    private static func cloudflareErrorCode(from data: Data) -> Int? {
        struct ErrorEnvelope: Decodable {
            let errors: [CFAPIError]?
        }
        return (try? JSONDecoder().decode(ErrorEnvelope.self, from: data))?.errors?.first?.code
    }

    private static func sanitizedEndpoint(_ url: URL?) -> String {
        guard let url = url else { return "unknown" }
        let known: Set<String> = [
            "client", "v4", "zones", "dns_records", "accounts", "workers", "scripts",
            "routes", "settings", "firewall", "rules", "access_rules", "pagerules",
            "analytics", "dashboard", "secrets", "storage", "kv", "namespaces",
            "keys", "values", "pages", "projects", "r2", "buckets", "queues",
            "ssl", "certificate_packs", "certificates", "dnssec", "zone_lockdown",
            "rulesets", "phases", "entrypoint", "schedules", "universal",
            "purge_cache", "user", "tokens", "verify", "domains", "versions",
            "deployments", "tails", "graphql", "d1", "database", "retry", "rollback",
            "cors", "lifecycle", "event_notifications", "managed", "custom",
            "consumers", "purge", "metrics", "query", "import",
            "email", "routing", "addresses", "catch_all", "cfd_tunnel",
            "configurations", "connections", "teamnet", "access", "apps",
            "policies", "gateway", "devices", "registrations", "organizations",
            "lists", "items", "challenges", "widgets", "rotate_secret",
            "audit_logs", "registrar"
        ]
        let parts = url.path.split(separator: "/").map { part -> String in
            let value = String(part)
            return known.contains(value) ? value : ":id"
        }
        return "/" + parts.joined(separator: "/")
    }

    /// 完整读取 page/per_page 分页接口。
    func fetchPaged<T: Decodable>(path: String, perPage: Int = 100) async throws -> [T] {
        var all: [T] = []
        var page = 1
        while page <= 1000 {
            let separator = path.contains("?") ? "&" : "?"
            let request = try makeRequest(path: "\(path)\(separator)page=\(page)&per_page=\(perPage)")
            let data = try await perform(request)
            let decoded = try decodeFull(data, as: [T].self)
            all.append(contentsOf: decoded.result)
            if let totalPages = decoded.info?.totalPages {
                if page >= totalPages { break }
            } else if let totalCount = decoded.info?.totalCount {
                if all.count >= totalCount || decoded.result.isEmpty { break }
            } else if decoded.result.count < perPage {
                break
            }
            page += 1
        }
        return all
    }

    func validate(success: Bool, errors: [CFAPIError]) throws {
        guard success, errors.isEmpty else {
            let messages = errors.map { "\($0.code): \($0.message)" }
            throw CFServiceError.cloudflare(messages.isEmpty ? ["接口返回失败，请检查凭证权限"] : messages)
        }
    }

    func decodeFull<T: Decodable>(_ data: Data, as type: T.Type) throws -> (result: T, info: CFResultInfo?) {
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

    func validateOnly(_ data: Data) throws {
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
        try await fetchPaged(path: "/zones", perPage: 50)
    }

    func verifyCredentials() async throws {
        _ = try await fetchZones()
    }

    func fetchRecords(zoneID: String) async throws -> [CFDNSRecord] {
        try await fetchPaged(path: "/zones/\(zoneID)/dns_records", perPage: 100)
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

    // MARK: - 账户

    func fetchAccounts() async throws -> [CFAccountInfo] {
        try await fetchPaged(path: "/accounts", perPage: 50)
    }

    // MARK: - Workers 脚本

    func fetchWorkers(accountID: String) async throws -> [CFWorkerScript] {
        let request = try makeRequest(path: "/accounts/\(accountID)/workers/scripts")
        let data = try await perform(request)
        return try decodeFull(data, as: [CFWorkerScript].self).result
    }

    /// 下载脚本源码。Cloudflare 返回 multipart/form-data，需解析 worker.js 部分。
    func downloadWorkerSource(accountID: String, scriptName: String) async throws -> String {
        let encoded = scriptName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? scriptName
        let request = try makeRequest(
            path: "/accounts/\(accountID)/workers/scripts/\(encoded)?download=true"
        )
        let data = try await perform(request)

        guard let raw = String(data: data, encoding: .utf8) else {
            throw CFServiceError.decode("脚本内容不是有效的 UTF-8 文本")
        }
        return Self.extractMultipartPart(named: "worker.js", from: raw) ?? raw
    }

    func deleteWorker(accountID: String, scriptName: String) async throws {
        let encoded = scriptName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? scriptName
        let request = try makeRequest(
            path: "/accounts/\(accountID)/workers/scripts/\(encoded)",
            method: "DELETE"
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    /// 读取脚本现有设置（bindings、compatibility_date 等），编辑源码时原样保留。
    func fetchWorkerSettings(accountID: String, scriptName: String) async throws -> CFWorkerSettings {
        let encoded = scriptName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? scriptName
        let request = try makeRequest(
            path: "/accounts/\(accountID)/workers/scripts/\(encoded)/settings"
        )
        let data = try await perform(request)
        return try decodeFull(data, as: CFWorkerSettings.self).result
    }

    /// 上传新源码。ES module 脚本必须用 multipart + metadata，且保留 bindings 等配置。
    func updateWorkerSource(
        accountID: String,
        scriptName: String,
        source: String,
        settings: CFWorkerSettings
    ) async throws {
        let encoded = scriptName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? scriptName
        let moduleName = "worker.js"
        let metadata = WorkerUploadMetadata(
            mainModule: moduleName,
            compatibilityDate: settings.compatibilityDate,
            compatibilityFlags: settings.compatibilityFlags,
            bindings: settings.bindings
        )

        let metadataData = try JSONEncoder().encode(metadata)
        guard let metadataJSON = String(data: metadataData, encoding: .utf8) else {
            throw CFServiceError.decode("metadata 编码失败")
        }

        let boundary = "----CFManagerBoundary\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        var body = Data()
        body.append(Self.multipartPart(
            boundary: boundary,
            name: "metadata",
            contentType: "application/json",
            filename: nil,
            content: metadataJSON
        ))
        body.append(Self.multipartPart(
            boundary: boundary,
            name: moduleName,
            contentType: "application/javascript+module",
            filename: moduleName,
            content: source
        ))
        body.append(Data("--\(boundary)--\r\n".utf8))

        var request = try makeRequest(
            path: "/accounts/\(accountID)/workers/scripts/\(encoded)",
            method: "PUT"
        )
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        let data = try await perform(request)
        try validateOnly(data)
    }

    // MARK: - Workers 路由

    func fetchRoutes(zoneID: String) async throws -> [CFWorkerRoute] {
        let request = try makeRequest(path: "/zones/\(zoneID)/workers/routes")
        let data = try await perform(request)
        return try decodeFull(data, as: [CFWorkerRoute].self).result
    }

    func createRoute(zoneID: String, pattern: String, script: String) async throws -> CFWorkerRoute {
        let request = try makeRequest(
            path: "/zones/\(zoneID)/workers/routes",
            method: "POST",
            body: WorkerRouteDraft(pattern: pattern, script: script)
        )
        let data = try await perform(request)
        return try decodeFull(data, as: CFWorkerRoute.self).result
    }

    func deleteRoute(zoneID: String, routeID: String) async throws {
        let request = try makeRequest(
            path: "/zones/\(zoneID)/workers/routes/\(routeID)",
            method: "DELETE"
        )
        let data = try await perform(request)
        try validateOnly(data)
    }

    // MARK: - multipart 构造与解析

    private static func multipartPart(
        boundary: String,
        name: String,
        contentType: String,
        filename: String?,
        content: String
    ) -> Data {
        var header = "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\""
        if let filename = filename {
            header += "; filename=\"\(filename)\""
        }
        header += "\r\nContent-Type: \(contentType)\r\n\r\n"
        var data = Data(header.utf8)
        data.append(Data(content.utf8))
        data.append(Data("\r\n".utf8))
        return data
    }

    private static func extractMultipartPart(named name: String, from raw: String) -> String? {
        // 取第一行 boundary（形如 --xxxxxxxx）
        guard let firstBreak = raw.range(of: "\r\n") else { return nil }
        let boundary = String(raw[raw.startIndex..<firstBreak.lowerBound])
        guard boundary.hasPrefix("--") else { return nil }

        let separator = "\r\n" + boundary
        let parts = raw.components(separatedBy: separator)
        for part in parts {
            guard part.contains("name=\"\(name)\"") else { continue }
            guard let headerEnd = part.range(of: "\r\n\r\n") else { continue }
            var body = String(part[headerEnd.upperBound...])
            // 去掉结尾的 CRLF
            while body.hasSuffix("\r\n") { body.removeLast(2) }
            // 去掉 UTF-8 BOM
            if body.hasPrefix("\u{FEFF}") { body.removeFirst() }
            return body
        }
        return nil
    }
}
