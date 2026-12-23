import Foundation
import UIKit

struct RemoteLogEvent: Codable, Identifiable {
    let id: String
    let ts: String
    let deviceId: String
    let appVersion: String
    let build: String
    let osVersion: String
    let deviceModel: String
    let event: String
    let level: String
    let durationMs: Int?
    let httpStatus: Int?
    let errorCode: Int?
    let count: Int?
    let detail: String?
}

private struct RemoteLogBatch: Encodable {
    let deviceId: String
    let appVersion: String
    let events: [RemoteLogEvent]
}

/// 远程日志：只上报事件、错误码、耗时和数量，不上报凭证与资源内容。
/// endpoint 默认来自构建配置，设置页可覆盖；ingest token 只来自构建配置。
@MainActor
final class RemoteLog: ObservableObject {
    static let shared = RemoteLog()

    @Published private(set) var isEnabled: Bool
    @Published private(set) var pendingCount = 0
    @Published private(set) var lastSuccessAt: Date?
    @Published private(set) var lastFailure: String?
    @Published private(set) var endpointOverride: String

    let deviceID: String

    private let enabledKey = "cf_remote_log_enabled"
    private let deviceIDKey = "cf_remote_log_device_id"
    private let endpointOverrideKey = "cf_remote_log_endpoint_override"
    private let lastSuccessKey = "cf_remote_log_last_success"
    private let maxQueueCount = 500
    private let batchSize = 50

    private var queue: [RemoteLogEvent] = []
    private var isFlushing = false
    private var flushScheduled = false
    private var retryAttempt = 0
    private var nextRetryAt: Date?
    private var started = false

    private init() {
        let defaults = UserDefaults.standard
        if let saved = defaults.string(forKey: deviceIDKey), !saved.isEmpty {
            deviceID = saved
        } else {
            let generated = UUID().uuidString.lowercased()
            deviceID = generated
            defaults.set(generated, forKey: deviceIDKey)
        }
        if defaults.object(forKey: enabledKey) == nil {
            isEnabled = true
        } else {
            isEnabled = defaults.bool(forKey: enabledKey)
        }
        endpointOverride = defaults.string(forKey: endpointOverrideKey) ?? ""
        if let saved = defaults.object(forKey: lastSuccessKey) as? Date {
            lastSuccessAt = saved
        }
        loadQueue()
    }

    var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
    }

    var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown"
    }

    var buildEndpoint: String {
        let raw = Bundle.main.object(forInfoDictionaryKey: "CFManagerLogEndpoint") as? String ?? ""
        return Self.normalizedEndpoint(raw)
    }

    var effectiveEndpoint: String {
        let override = Self.normalizedEndpoint(endpointOverride)
        return override.isEmpty ? buildEndpoint : override
    }

    var hasIngestToken: Bool {
        !ingestToken.isEmpty
    }

    private var ingestToken: String {
        let raw = Bundle.main.object(forInfoDictionaryKey: "CFManagerLogIngestToken") as? String ?? ""
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("$(") { return "" }
        return trimmed
    }

    func start() {
        guard !started else { return }
        started = true
        log(event: "app_launch", detail: "endpointConfigured=\(!effectiveEndpoint.isEmpty) tokenConfigured=\(hasIngestToken)")
        Task { await flush() }
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: enabledKey)
        if enabled {
            log(event: "remote_log_enabled")
            Task { await flush(force: true) }
        }
    }

    @discardableResult
    func setEndpointOverride(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            endpointOverride = ""
            UserDefaults.standard.removeObject(forKey: endpointOverrideKey)
            return true
        }
        let normalized = Self.normalizedEndpoint(trimmed)
        guard !normalized.isEmpty else { return false }
        endpointOverride = normalized
        UserDefaults.standard.set(normalized, forKey: endpointOverrideKey)
        nextRetryAt = nil
        retryAttempt = 0
        return true
    }

    func log(
        event: String,
        level: String = "info",
        durationMs: Int? = nil,
        httpStatus: Int? = nil,
        errorCode: Int? = nil,
        count: Int? = nil,
        detail: String? = nil
    ) {
        guard isEnabled else { return }
        let safeDetail = detail.map { String($0.prefix(200)) }
        let item = RemoteLogEvent(
            id: UUID().uuidString.lowercased(),
            ts: ISO8601DateFormatter().string(from: Date()),
            deviceId: deviceID,
            appVersion: appVersion,
            build: buildNumber,
            osVersion: UIDevice.current.systemVersion,
            deviceModel: Self.deviceModel,
            event: String(event.prefix(80)),
            level: level,
            durationMs: durationMs,
            httpStatus: httpStatus,
            errorCode: errorCode,
            count: count,
            detail: safeDetail
        )
        queue.append(item)
        if queue.count > maxQueueCount {
            queue.removeFirst(queue.count - maxQueueCount)
        }
        pendingCount = queue.count
        saveQueue()
        scheduleFlush()
    }

    func sendTest() async -> String {
        log(event: "remote_log_test", detail: "manual")
        let ok = await flush(force: true)
        if ok {
            return "测试日志已发送"
        }
        return lastFailure ?? "测试日志发送失败，已留在待发队列"
    }

    @discardableResult
    func flush(force: Bool = false) async -> Bool {
        guard isEnabled, !queue.isEmpty, !isFlushing else { return queue.isEmpty }
        if !force, let nextRetryAt = nextRetryAt, Date() < nextRetryAt {
            return false
        }
        let endpoint = effectiveEndpoint
        guard !endpoint.isEmpty, let url = URL(string: endpoint + "/ingest") else {
            lastFailure = "远程日志 endpoint 未配置或无效"
            return false
        }
        guard hasIngestToken else {
            lastFailure = "此构建未注入远程日志上报令牌，日志只保存在本机队列"
            return false
        }

        isFlushing = true
        defer { isFlushing = false }

        while !queue.isEmpty {
            let batch = Array(queue.prefix(batchSize))
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.timeoutInterval = 12
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(ingestToken, forHTTPHeaderField: "X-Ingest-Token")
            do {
                request.httpBody = try JSONEncoder().encode(
                    RemoteLogBatch(deviceId: deviceID, appVersion: appVersion, events: batch)
                )
                let (_, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    registerFailure("服务器返回 HTTP \(status)")
                    return false
                }
            } catch {
                registerFailure(error.localizedDescription)
                return false
            }

            let sentIDs = Set(batch.map { $0.id })
            queue.removeAll { sentIDs.contains($0.id) }
            pendingCount = queue.count
            saveQueue()
            retryAttempt = 0
            nextRetryAt = nil
            lastFailure = nil
            lastSuccessAt = Date()
            UserDefaults.standard.set(lastSuccessAt, forKey: lastSuccessKey)
        }
        return true
    }

    private func registerFailure(_ message: String) {
        lastFailure = message
        retryAttempt = min(retryAttempt + 1, 6)
        let delay = min(pow(2.0, Double(retryAttempt)) * 5.0, 300.0)
        nextRetryAt = Date().addingTimeInterval(delay)
        scheduleFlush(delaySeconds: delay)
    }

    private func scheduleFlush(delaySeconds: Double = 2.0) {
        guard !flushScheduled else { return }
        flushScheduled = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delaySeconds * 1_000_000_000))
            flushScheduled = false
            await flush()
        }
    }

    private var queueURL: URL? {
        guard let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return directory.appendingPathComponent("cf-manager-log-queue.json")
    }

    private func loadQueue() {
        guard let url = queueURL,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([RemoteLogEvent].self, from: data) else {
            pendingCount = 0
            return
        }
        queue = Array(decoded.suffix(maxQueueCount))
        pendingCount = queue.count
    }

    private func saveQueue() {
        guard let url = queueURL else { return }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try JSONEncoder().encode(queue)
            try data.write(to: url, options: .atomic)
        } catch {
            lastFailure = "待发日志保存失败：\(error.localizedDescription)"
        }
    }

    static func normalizedEndpoint(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("$(") { return "" }
        while value.hasSuffix("/") { value.removeLast() }
        guard let url = URL(string: value),
              url.scheme == "https",
              url.host != nil else {
            return ""
        }
        return value
    }

    private static var deviceModel: String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let mirror = Mirror(reflecting: systemInfo.machine)
        let identifier = mirror.children.reduce(into: "") { result, child in
            if let value = child.value as? Int8, value != 0 {
                result.append(Character(UnicodeScalar(UInt8(value))))
            }
        }
        return identifier.isEmpty ? UIDevice.current.model : identifier
    }
}
