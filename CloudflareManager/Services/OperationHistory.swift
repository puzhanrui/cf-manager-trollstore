import Foundation

struct DNSRecordSnapshot: Codable, Identifiable, Hashable {
    let id: String
    let type: String
    let name: String
    let content: String
    let ttl: Int
    let proxied: Bool?
    let priority: Int?

    init(record: CFDNSRecord) {
        id = record.id
        type = record.type
        name = record.name
        content = record.content
        ttl = record.ttl
        proxied = record.proxied
        priority = record.priority
    }

    var draft: DNSRecordDraft {
        DNSRecordDraft(
            type: type,
            name: name,
            content: content,
            ttl: ttl,
            proxied: proxied,
            priority: priority
        )
    }

    func matchesFields(of record: CFDNSRecord) -> Bool {
        type == record.type
            && name == record.name
            && content == record.content
            && ttl == record.ttl
            && proxied == record.proxied
            && priority == record.priority
    }

    var identityKey: String {
        "\(type)|\(name)|\(content)|\(priority.map(String.init) ?? "")"
    }
}

struct OperationHistoryEntry: Codable, Identifiable {
    let id: String
    let createdAt: Date
    let accountID: String
    let accountName: String
    let zoneID: String?
    let zoneName: String?
    let kind: String
    let title: String
    let detail: String
    let reversible: Bool
    let snapshot: [DNSRecordSnapshot]?

    init(
        accountID: String,
        accountName: String,
        zoneID: String? = nil,
        zoneName: String? = nil,
        kind: String,
        title: String,
        detail: String,
        reversible: Bool,
        snapshot: [DNSRecordSnapshot]? = nil
    ) {
        id = UUID().uuidString
        createdAt = Date()
        self.accountID = accountID
        self.accountName = accountName
        self.zoneID = zoneID
        self.zoneName = zoneName
        self.kind = kind
        self.title = title
        self.detail = detail
        self.reversible = reversible
        self.snapshot = snapshot
    }
}

@MainActor
final class OperationHistoryStore: ObservableObject {
    static let shared = OperationHistoryStore()

    @Published private(set) var entries: [OperationHistoryEntry] = []
    private let maxEntries = 100

    private init() {
        load()
    }

    func add(_ entry: OperationHistoryEntry) {
        entries.insert(entry, at: 0)
        if entries.count > maxEntries {
            entries = Array(entries.prefix(maxEntries))
        }
        save()
    }

    func clear() {
        entries = []
        save()
    }

    private var fileURL: URL? {
        guard let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return directory.appendingPathComponent("cf-manager-operation-history.json")
    }

    private func load() {
        guard let url = fileURL,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([OperationHistoryEntry].self, from: data) else {
            entries = []
            return
        }
        entries = Array(decoded.prefix(maxEntries))
    }

    private func save() {
        guard let url = fileURL else { return }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try JSONEncoder().encode(entries)
            try data.write(to: url, options: .atomic)
        } catch {
            RemoteLog.shared.log(event: "history_save_failed", level: "error", detail: error.localizedDescription)
        }
    }
}

struct DNSRestorePlan {
    var creates: [DNSRecordSnapshot] = []
    var updates: [(current: CFDNSRecord, target: DNSRecordSnapshot)] = []
    var deletes: [CFDNSRecord] = []
    var unchanged = 0

    var safeChangeCount: Int { creates.count + updates.count }
    var fullChangeCount: Int { safeChangeCount + deletes.count }
}

enum DNSRestorePlanner {
    static func plan(snapshot: [DNSRecordSnapshot], current: [CFDNSRecord]) -> DNSRestorePlan {
        var plan = DNSRestorePlan()
        var remaining = current

        for target in snapshot {
            var matchedIndex = remaining.firstIndex { $0.id == target.id }
            if matchedIndex == nil {
                matchedIndex = remaining.firstIndex {
                    DNSRecordSnapshot(record: $0).identityKey == target.identityKey
                }
            }
            guard let index = matchedIndex else {
                plan.creates.append(target)
                continue
            }
            let currentRecord = remaining.remove(at: index)
            if target.matchesFields(of: currentRecord) {
                plan.unchanged += 1
            } else {
                plan.updates.append((current: currentRecord, target: target))
            }
        }
        plan.deletes = remaining
        return plan
    }
}

extension CloudflareAPI {
    @MainActor
    func recordHistory(
        zoneID: String? = nil,
        zoneName: String? = nil,
        kind: String,
        title: String,
        detail: String,
        reversible: Bool,
        snapshot: [DNSRecordSnapshot]? = nil
    ) {
        OperationHistoryStore.shared.add(OperationHistoryEntry(
            accountID: contextAccountID,
            accountName: contextAccountName,
            zoneID: zoneID,
            zoneName: zoneName,
            kind: kind,
            title: title,
            detail: detail,
            reversible: reversible,
            snapshot: snapshot
        ))
    }

    func dnsSnapshot(zoneID: String) async -> [DNSRecordSnapshot]? {
        do {
            return try await fetchRecords(zoneID: zoneID).map(DNSRecordSnapshot.init)
        } catch {
            return nil
        }
    }
}
