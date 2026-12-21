import Foundation

// MARK: - 通用：可变类型的设置值（Cloudflare settings 的 value 可能是字符串/数字/布尔）

enum CFSettingValue: Codable, CustomStringConvertible {
    case string(String)
    case int(Int)
    case bool(Bool)
    case null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { self = .string(s) }
        else if let i = try? c.decode(Int.self) { self = .int(i) }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else { self = .null }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .int(let i): try c.encode(i)
        case .bool(let b): try c.encode(b)
        case .null: try c.encodeNil()
        }
    }

    var description: String {
        switch self {
        case .string(let s): return s
        case .int(let i): return "\(i)"
        case .bool(let b): return b ? "on" : "off"
        case .null: return "—"
        }
    }
}

// MARK: - DNS 批量导入

/// BIND  zone 文件的解析结果
struct DNSParseResult {
    var drafts: [DNSRecordDraft] = []
    var warnings: [String] = []
}

enum BINDParser {
    /// 解析 BIND / zone 文本为 DNSRecordDraft 列表。
    /// 支持 $ORIGIN、$TTL、相对名称、@、MX/SRV 优先级、带引号的 TXT。
    static func parse(_ text: String, zoneName: String) -> DNSParseResult {
        var result = DNSParseResult()
        var origin = zoneName
        var defaultTTL = 1

        let lines = text.split(whereSeparator: \.isNewline)
        for rawLine in lines {
            var line = stripComment(String(rawLine)).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            if line.hasPrefix("$") {
                let parts = tokenize(line)
                guard parts.count >= 2 else { continue }
                switch parts[0].uppercased() {
                case "$ORIGIN":
                    origin = normalizeName(parts[1], zoneName: zoneName, origin: zoneName)
                case "$TTL":
                    if let ttl = parseTTL(parts[1]) { defaultTTL = ttl }
                default:
                    break
                }
                continue
            }

            let tokens = tokenize(line)
            guard tokens.count >= 3 else {
                result.warnings.append("跳过无法识别的行：\(line)")
                continue
            }

            var i = 0
            let nameToken = tokens[i]; i += 1

            var ttl = defaultTTL
            if i < tokens.count, let parsed = parseTTL(tokens[i]) {
                ttl = parsed
                i += 1
            }
            if i < tokens.count, ["IN", "CH", "HS"].contains(tokens[i].uppercased()) {
                i += 1
            }
            guard i < tokens.count else {
                result.warnings.append("缺少记录类型：\(line)")
                continue
            }
            let type = tokens[i].uppercased(); i += 1
            guard i < tokens.count else {
                result.warnings.append("缺少记录内容：\(line)")
                continue
            }

            var priority: Int?
            if ["MX", "SRV"].contains(type), let p = Int(tokens[i]) {
                priority = p
                i += 1
            }

            let rdata = tokens[i...].joined(separator: " ")
            let draft = DNSRecordDraft(
                type: type,
                name: normalizeName(nameToken, zoneName: zoneName, origin: origin),
                content: rdata,
                ttl: ttl,
                proxied: false,
                priority: priority
            )
            result.drafts.append(draft)
        }
        return result
    }

    private static func stripComment(_ line: String) -> String {
        var inQuote = false
        var escaped = false
        var out = ""
        for ch in line {
            if ch == ";" && !inQuote { break }
            if ch == "\"" && !escaped { inQuote.toggle() }
            out.append(ch)
            escaped = (ch == "\\" && !escaped)
            if ch != "\\" { escaped = false }
        }
        return out
    }

    private static func tokenize(_ line: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inQuote = false
        var escaped = false
        for ch in line {
            if ch == "\"" && !escaped {
                inQuote.toggle()
                current.append(ch)
            } else if ch.isWhitespace && !inQuote {
                if !current.isEmpty { tokens.append(current); current = "" }
            } else {
                current.append(ch)
            }
            escaped = (ch == "\\" && !escaped)
            if ch != "\\" { escaped = false }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }

    private static func parseTTL(_ token: String) -> Int? {
        if let n = Int(token) { return n }
        let units: [Character: Int] = ["s": 1, "m": 60, "h": 3600, "d": 86400, "w": 604800]
        guard let last = token.last, let mul = units[last] else { return nil }
        guard let n = Int(token.dropLast()) else { return nil }
        return n * mul
    }

    private static func normalizeName(_ token: String, zoneName: String, origin: String) -> String {
        if token == "@" || token == "." { return zoneName }
        if token.hasSuffix(".") { return String(token.dropLast()) }
        if token.contains(".") { return token }
        return "\(token).\(origin)"
    }
}

enum BINDExporter {
    static func export(records: [CFDNSRecord], zoneName: String) -> String {
        var lines = ["$ORIGIN \(zoneName).", "$TTL 300", ""]
        for r in records {
            let name = r.name == zoneName ? "@" : r.name
            var cols = [name, "\(r.ttl)", "IN", r.type.uppercased()]
            if let p = r.priority { cols.append("\(p)") }
            cols.append(r.content)
            lines.append(cols.joined(separator: "\t"))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

struct DNSImportSummary {
    var succeeded = 0
    var failures: [String] = []
}

// MARK: - 域名设置

struct CFZoneSetting: Codable, Identifiable {
    let id: String
    let value: CFSettingValue
    let editable: Bool?
    let modifiedOn: String?

    enum CodingKeys: String, CodingKey {
        case id, value, editable
        case modifiedOn = "modified_on"
    }
}

struct CFSettingUpdate: Encodable {
    let value: CFSettingValue
}

struct CFZonePatch: Encodable {
    let paused: Bool
}

// MARK: - 防火墙规则

struct CFFirewallRule: Codable, Identifiable {
    let id: String
    let action: String?
    let description: String?
    let paused: Bool?
    let priority: Int?
    let filter: CFFirewallFilter?
}

struct CFFirewallFilter: Codable {
    let id: String?
    let expression: String?
    let description: String?
}

struct CFFirewallRuleDraft: Encodable {
    let action: String
    let description: String
    let filter: CFFirewallFilterDraft
}

struct CFFirewallFilterDraft: Encodable {
    let expression: String
    let description: String
}

struct CFFirewallRuleDelete: Encodable {
    let id: String
}

// MARK: - Page Rules

struct CFPageRule: Codable, Identifiable {
    let id: String
    let status: String?
    let priority: Int?
    let targets: [CFPageRuleTarget]?
    let actions: [CFPageRuleAction]?
    let modifiedOn: String?

    enum CodingKeys: String, CodingKey {
        case id, status, priority, targets, actions
        case modifiedOn = "modified_on"
    }

    var pattern: String {
        targets?.first?.constraint?.value ?? "—"
    }
}

struct CFPageRuleTarget: Codable {
    let target: String?
    let constraint: CFPageRuleConstraint?
}

struct CFPageRuleConstraint: Codable {
    let value: String?
    let `operator`: String?
}

struct CFPageRuleAction: Codable {
    let id: String?
    let value: CFSettingValue?
}

struct CFPageRuleDraft: Encodable {
    let targets: [CFPageRuleTargetDraft]
    let actions: [CFPageRuleActionDraft]
    let priority: Int
    let status: String
}

struct CFPageRuleTargetDraft: Encodable {
    let target: String
    let constraint: CFPageRuleConstraintDraft
}

struct CFPageRuleConstraintDraft: Encodable {
    let `operator`: String
    let value: String
}

struct CFPageRuleActionDraft: Encodable {
    let id: String
    let value: String
}

struct CFPageRuleStatusUpdate: Encodable {
    let status: String
}

// MARK: - 流量统计

struct CFAnalyticsDashboard: Decodable {
    let totals: CFAnalyticsTotals?
}

struct CFAnalyticsTotals: Decodable {
    let requests: CFAnalyticsStat?
    let bandwidth: CFAnalyticsStat?
    let threats: CFAnalyticsStat?
    let pageviews: CFAnalyticsStat?
    let uniques: CFAnalyticsStat?
}

struct CFAnalyticsStat: Decodable {
    let total: Int?
    let cached: Int?
    let uncached: Int?

    enum CodingKeys: String, CodingKey {
        case total = "all"
        case cached, uncached
    }
}

// MARK: - Workers Secrets

struct CFSecret: Codable, Identifiable {
    let name: String
    let type: String?
    var id: String { name }
}

struct CFSecretDraft: Encodable {
    let name: String
    let text: String
}

// MARK: - KV 命名空间

struct CFKVNamespace: Codable, Identifiable {
    let id: String
    let title: String
}

struct CFKVNamespaceDraft: Encodable {
    let title: String
}

struct CFKVKey: Codable, Identifiable {
    let name: String
    let expiration: Int?
    var id: String { name }
}
