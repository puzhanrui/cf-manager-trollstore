import Foundation
import CryptoKit

struct R2S3Credentials {
    let accessKeyID: String
    let secretAccessKey: String

    var isComplete: Bool {
        !accessKeyID.trimmingCharacters(in: .whitespaces).isEmpty
            && !secretAccessKey.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

/// R2 S3 凭证按 Cloudflare 账户隔离存钥匙串；key 用账户 ID，不含秘密本身。
enum R2S3CredentialStore {
    static func load(cloudflareAccountID: String) -> R2S3Credentials? {
        guard let access = KeychainStore.read(account: "r2s3.\(cloudflareAccountID).access"),
              let secret = KeychainStore.read(account: "r2s3.\(cloudflareAccountID).secret"),
              !access.isEmpty, !secret.isEmpty else {
            return nil
        }
        return R2S3Credentials(accessKeyID: access, secretAccessKey: secret)
    }

    static func save(_ credentials: R2S3Credentials, cloudflareAccountID: String) -> Bool {
        KeychainStore.saveAndVerify(
            credentials.accessKeyID.trimmingCharacters(in: .whitespacesAndNewlines),
            account: "r2s3.\(cloudflareAccountID).access"
        ) && KeychainStore.saveAndVerify(
            credentials.secretAccessKey.trimmingCharacters(in: .whitespacesAndNewlines),
            account: "r2s3.\(cloudflareAccountID).secret"
        )
    }

    static func delete(cloudflareAccountID: String) {
        KeychainStore.delete(account: "r2s3.\(cloudflareAccountID).access")
        KeychainStore.delete(account: "r2s3.\(cloudflareAccountID).secret")
    }
}

struct R2ObjectItem: Identifiable, Equatable {
    let key: String
    let size: Int64
    let etag: String?
    let lastModified: String?
    let storageClass: String?

    var id: String { key }
    var displayName: String {
        key.split(separator: "/").last.map(String.init) ?? key
    }
}

struct R2ListResult {
    var prefixes: [String] = []
    var objects: [R2ObjectItem] = []
    var isTruncated = false
    var nextContinuationToken: String?
}

struct R2ObjectMetadata {
    var contentType: String?
    var contentLength: Int64?
    var etag: String?
    var lastModified: String?
    var customMetadata: [String: String] = [:]
}

enum R2S3Error: LocalizedError {
    case http(status: Int, message: String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .http(let status, let message):
            return "R2 S3 HTTP \(status)：\(message)"
        case .invalidResponse:
            return "R2 S3 返回了无法识别的响应"
        }
    }
}

/// R2 S3 兼容客户端：path-style + SigV4（region auto，service s3）。
/// 只做对象操作；桶配置走 Cloudflare 管理 API。对象内容不进远程日志。
final class R2S3Client {
    private let accountID: String
    private let credentials: R2S3Credentials
    private let session: URLSession
    private var currentTask: URLSessionTask?

    init(accountID: String, credentials: R2S3Credentials) {
        self.accountID = accountID
        self.credentials = credentials
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 3600
        self.session = URLSession(configuration: config)
    }

    func cancelCurrentTransfer() {
        currentTask?.cancel()
    }

    // MARK: - 对象操作

    func listObjects(
        bucket: String,
        prefix: String,
        continuationToken: String? = nil
    ) async throws -> R2ListResult {
        var query: [(String, String)] = [
            ("list-type", "2"),
            ("delimiter", "/"),
            ("max-keys", "200")
        ]
        if !prefix.isEmpty { query.append(("prefix", prefix)) }
        if let token = continuationToken, !token.isEmpty {
            query.append(("continuation-token", token))
        }
        let request = try signedRequest(
            method: "GET",
            bucket: bucket,
            key: nil,
            query: query,
            payloadHash: Self.emptyHash
        )
        let data = try await perform(request)
        return try R2ListXMLParser.parse(data)
    }

    func headObject(bucket: String, key: String) async throws -> R2ObjectMetadata {
        let request = try signedRequest(
            method: "HEAD",
            bucket: bucket,
            key: key,
            query: [],
            payloadHash: Self.emptyHash
        )
        let (_, response) = try await performWithResponse(request)
        guard let http = response as? HTTPURLResponse else {
            throw R2S3Error.invalidResponse
        }
        var metadata = R2ObjectMetadata()
        metadata.contentType = http.value(forHTTPHeaderField: "Content-Type")
        if let length = http.value(forHTTPHeaderField: "Content-Length") {
            metadata.contentLength = Int64(length)
        }
        metadata.etag = http.value(forHTTPHeaderField: "ETag")
        metadata.lastModified = http.value(forHTTPHeaderField: "Last-Modified")
        for (rawKey, value) in http.allHeaderFields {
            guard let name = rawKey as? String,
                  name.lowercased().hasPrefix("x-amz-meta-"),
                  let text = value as? String else { continue }
            metadata.customMetadata[String(name.dropFirst("x-amz-meta-".count))] = text
        }
        return metadata
    }

    func deleteObject(bucket: String, key: String) async throws {
        let request = try signedRequest(
            method: "DELETE",
            bucket: bucket,
            key: key,
            query: [],
            payloadHash: Self.emptyHash
        )
        _ = try await perform(request)
    }

    func uploadObject(
        bucket: String,
        key: String,
        fileURL: URL,
        contentType: String?,
        progress: @escaping (Double) -> Void
    ) async throws {
        var request = try signedRequest(
            method: "PUT",
            bucket: bucket,
            key: key,
            query: [],
            payloadHash: "UNSIGNED-PAYLOAD"
        )
        if let contentType = contentType, !contentType.isEmpty {
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        let delegate = TransferProgressDelegate(progress: progress)
        let transferSession = URLSession(
            configuration: .default,
            delegate: delegate,
            delegateQueue: nil
        )
        defer { transferSession.finishTasksAndInvalidate() }
        let task = transferSession.uploadTask(with: request, fromFile: fileURL)
        currentTask = task
        defer { currentTask = nil }
        let (data, response) = try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<(Data, URLResponse), Error>) in
            delegate.completion = { result in
                continuation.resume(with: result)
            }
            task.resume()
        }
        try validate(response: response, data: data)
    }

    func downloadObject(
        bucket: String,
        key: String,
        progress: @escaping (Double) -> Void
    ) async throws -> URL {
        let request = try signedRequest(
            method: "GET",
            bucket: bucket,
            key: key,
            query: [],
            payloadHash: Self.emptyHash
        )
        let delegate = TransferProgressDelegate(progress: progress)
        let transferSession = URLSession(
            configuration: .default,
            delegate: delegate,
            delegateQueue: nil
        )
        defer { transferSession.finishTasksAndInvalidate() }
        let task = transferSession.downloadTask(with: request)
        currentTask = task
        defer { currentTask = nil }
        let (tempURL, response) = try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<(URL, URLResponse), Error>) in
            delegate.downloadCompletion = { result in
                continuation.resume(with: result)
            }
            task.resume()
        }
        guard let http = response as? HTTPURLResponse else {
            throw R2S3Error.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let body = (try? Data(contentsOf: tempURL)) ?? Data()
            throw R2S3Error.http(
                status: http.statusCode,
                message: Self.errorMessage(from: body)
            )
        }
        let fileName = key.split(separator: "/").last.map(String.init) ?? "download"
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("cf-manager-r2-\(UUID().uuidString)")
            .appendingPathComponent(fileName.isEmpty ? "download" : fileName)
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: tempURL, to: destination)
        return destination
    }

    // MARK: - SigV4

    private static let emptyHash =
        "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"

    private func signedRequest(
        method: String,
        bucket: String,
        key: String?,
        query: [(String, String)],
        payloadHash: String
    ) throws -> URLRequest {
        let host = "\(accountID).r2.cloudflarestorage.com"
        var path = "/" + Self.encodeSegment(bucket)
        if let key = key, !key.isEmpty {
            path += "/" + key.split(separator: "/", omittingEmptySubsequences: false)
                .map { Self.encodeSegment(String($0)) }
                .joined(separator: "/")
        }
        var encodedPairs: [(String, String)] = []
        for pair in query {
            encodedPairs.append((Self.encodeQuery(pair.0), Self.encodeQuery(pair.1)))
        }
        encodedPairs.sort { lhs, rhs in
            if lhs.0 == rhs.0 { return lhs.1 < rhs.1 }
            return lhs.0 < rhs.0
        }
        var queryParts: [String] = []
        for pair in encodedPairs {
            queryParts.append(pair.0 + "=" + pair.1)
        }
        let canonicalQuery = queryParts.joined(separator: "&")

        let now = Date()
        let amzDate = Self.amzDateFormatter.string(from: now)
        let dateStamp = String(amzDate.prefix(8))
        let canonicalHeaders =
            "host:\(host)\nx-amz-content-sha256:\(payloadHash)\nx-amz-date:\(amzDate)\n"
        let signedHeaders = "host;x-amz-content-sha256;x-amz-date"
        let canonicalRequest = [
            method,
            path,
            canonicalQuery,
            canonicalHeaders,
            signedHeaders,
            payloadHash
        ].joined(separator: "\n")

        let scope = "\(dateStamp)/auto/s3/aws4_request"
        let stringToSign = [
            "AWS4-HMAC-SHA256",
            amzDate,
            scope,
            Self.sha256Hex(Data(canonicalRequest.utf8))
        ].joined(separator: "\n")

        let kDate = Self.hmac(
            key: Data("AWS4\(credentials.secretAccessKey)".utf8),
            message: Data(dateStamp.utf8)
        )
        let kRegion = Self.hmac(key: kDate, message: Data("auto".utf8))
        let kService = Self.hmac(key: kRegion, message: Data("s3".utf8))
        let kSigning = Self.hmac(key: kService, message: Data("aws4_request".utf8))
        let signature = Self.hmac(key: kSigning, message: Data(stringToSign.utf8))
            .map { String(format: "%02x", $0) }
            .joined()

        var urlText = "https://\(host)\(path)"
        if !canonicalQuery.isEmpty { urlText += "?\(canonicalQuery)" }
        guard let url = URL(string: urlText) else {
            throw R2S3Error.invalidResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(amzDate, forHTTPHeaderField: "x-amz-date")
        request.setValue(payloadHash, forHTTPHeaderField: "x-amz-content-sha256")
        request.setValue(
            "AWS4-HMAC-SHA256 Credential=\(credentials.accessKeyID)/\(scope), "
                + "SignedHeaders=\(signedHeaders), Signature=\(signature)",
            forHTTPHeaderField: "Authorization"
        )
        return request
    }

    private static let amzDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return formatter
    }()

    private static func encodeSegment(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private static func encodeQuery(_ value: String) -> String {
        encodeSegment(value)
    }

    private static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func hmac(key: Data, message: Data) -> Data {
        let symmetricKey = SymmetricKey(data: key)
        return Data(HMAC<SHA256>.authenticationCode(for: message, using: symmetricKey))
    }

    // MARK: - 响应处理

    private func perform(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await performWithResponse(request)
        try validate(response: response, data: data)
        return data
    }

    private func performWithResponse(
        _ request: URLRequest
    ) async throws -> (Data, URLResponse) {
        let started = Date()
        do {
            let result = try await session.data(for: request)
            if let http = result.1 as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                await logFailure(
                    method: request.httpMethod ?? "GET",
                    status: http.statusCode,
                    started: started
                )
            }
            return result
        } catch {
            await logFailure(
                method: request.httpMethod ?? "GET",
                status: 0,
                started: started
            )
            throw error
        }
    }

    private func validate(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw R2S3Error.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw R2S3Error.http(
                status: http.statusCode,
                message: Self.errorMessage(from: data)
            )
        }
    }

    @MainActor
    private func logFailure(method: String, status: Int, started: Date) {
        RemoteLog.shared.log(
            event: "r2_s3_request_failed",
            level: "error",
            durationMs: Int(Date().timeIntervalSince(started) * 1000),
            httpStatus: status,
            detail: method
        )
    }

    private static func errorMessage(from data: Data) -> String {
        let raw = String(data: data, encoding: .utf8) ?? ""
        if let code = xmlValue(tag: "Code", in: raw) {
            let message = xmlValue(tag: "Message", in: raw) ?? ""
            return message.isEmpty ? code : "\(code)：\(message)"
        }
        return String(raw.prefix(300))
    }

    private static func xmlValue(tag: String, in text: String) -> String? {
        guard let start = text.range(of: "<\(tag)>"),
              let end = text.range(of: "</\(tag)>", range: start.upperBound..<text.endIndex) else {
            return nil
        }
        return String(text[start.upperBound..<end.lowerBound])
    }
}

// MARK: - 传输进度

private final class TransferProgressDelegate: NSObject, URLSessionTaskDelegate, URLSessionDownloadDelegate {
    private let progress: (Double) -> Void
    var completion: ((Result<(Data, URLResponse), Error>) -> Void)?
    var downloadCompletion: ((Result<(URL, URLResponse), Error>) -> Void)?
    private var receivedData = Data()

    init(progress: @escaping (Double) -> Void) {
        self.progress = progress
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        guard totalBytesExpectedToSend > 0 else { return }
        let value = Double(totalBytesSent) / Double(totalBytesExpectedToSend)
        DispatchQueue.main.async { self.progress(value) }
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive data: Data
    ) {
        receivedData.append(data)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let value = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        DispatchQueue.main.async { self.progress(value) }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // 系统会在回调返回后删除临时文件，先同步搬走。
        let copy = FileManager.default.temporaryDirectory
            .appendingPathComponent("cf-manager-r2-dl-\(UUID().uuidString)")
        do {
            try FileManager.default.moveItem(at: location, to: copy)
            if let response = downloadTask.response {
                downloadCompletion?(.success((copy, response)))
            } else {
                downloadCompletion?(.failure(R2S3Error.invalidResponse))
            }
        } catch {
            downloadCompletion?(.failure(error))
        }
        downloadCompletion = nil
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        if let error = error {
            completion?(.failure(error))
            downloadCompletion?(.failure(error))
        } else if let response = task.response {
            completion?(.success((receivedData, response)))
        }
        completion = nil
        downloadCompletion = nil
    }
}

// MARK: - ListObjectsV2 XML 解析

private final class R2ListXMLParser: NSObject, XMLParserDelegate {
    private var result = R2ListResult()
    private var currentElement = ""
    private var textBuffer = ""
    private var inContents = false
    private var inCommonPrefixes = false
    private var currentKey: String?
    private var currentSize: Int64 = 0
    private var currentETag: String?
    private var currentModified: String?
    private var currentStorageClass: String?
    private var parseError: Error?

    static func parse(_ data: Data) throws -> R2ListResult {
        let delegate = R2ListXMLParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else {
            throw delegate.parseError ?? R2S3Error.invalidResponse
        }
        return delegate.result
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentElement = elementName
        textBuffer = ""
        if elementName == "Contents" {
            inContents = true
            currentKey = nil
            currentSize = 0
            currentETag = nil
            currentModified = nil
            currentStorageClass = nil
        } else if elementName == "CommonPrefixes" {
            inCommonPrefixes = true
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBuffer += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let value = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName {
        case "Prefix" where inCommonPrefixes:
            if !value.isEmpty { result.prefixes.append(value) }
        case "Key" where inContents:
            currentKey = value
        case "Size" where inContents:
            currentSize = Int64(value) ?? 0
        case "ETag" where inContents:
            currentETag = value
        case "LastModified" where inContents:
            currentModified = value
        case "StorageClass" where inContents:
            currentStorageClass = value
        case "IsTruncated":
            result.isTruncated = value.lowercased() == "true"
        case "NextContinuationToken":
            result.nextContinuationToken = value.isEmpty ? nil : value
        case "Contents":
            if let key = currentKey, !key.isEmpty {
                result.objects.append(R2ObjectItem(
                    key: key,
                    size: currentSize,
                    etag: currentETag,
                    lastModified: currentModified,
                    storageClass: currentStorageClass
                ))
            }
            inContents = false
        case "CommonPrefixes":
            inCommonPrefixes = false
        default:
            break
        }
        textBuffer = ""
    }

    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
        self.parseError = parseError
    }
}
