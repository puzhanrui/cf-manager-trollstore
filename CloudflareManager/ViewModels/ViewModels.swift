import SwiftUI

@MainActor
final class ZoneListViewModel: ObservableObject {
    @Published var zones: [CFZone] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    let api: CloudflareAPI

    init(api: CloudflareAPI) {
        self.api = api
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            zones = try await api.fetchZones()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func verify() async -> String? {
        do {
            try await api.verifyCredentials()
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

@MainActor
final class DNSRecordViewModel: ObservableObject {
    @Published var records: [CFDNSRecord] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var toast: String?

    let api: CloudflareAPI
    let zoneID: String
    let zoneName: String

    init(api: CloudflareAPI, zoneID: String, zoneName: String = "") {
        self.api = api
        self.zoneID = zoneID
        self.zoneName = zoneName
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            records = try await api.fetchRecords(zoneID: zoneID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func delete(_ record: CFDNSRecord) async {
        let snapshot = records.map(DNSRecordSnapshot.init)
        do {
            try await api.deleteRecord(zoneID: zoneID, recordID: record.id)
            records.removeAll { $0.id == record.id }
            api.recordHistory(
                zoneID: zoneID,
                zoneName: zoneName,
                kind: "dns_delete",
                title: "删除 DNS 记录",
                detail: "\(zoneName)：删除 \(record.type) \(record.name)。删除前快照共 \(snapshot.count) 条。",
                reversible: true,
                snapshot: snapshot
            )
            showToast("已删除 \(record.name)")
        } catch {
            api.recordHistory(
                zoneID: zoneID,
                zoneName: zoneName,
                kind: "dns_delete_failed",
                title: "删除 DNS 记录失败",
                detail: "\(zoneName)：删除 \(record.type) \(record.name) 失败。",
                reversible: true,
                snapshot: snapshot
            )
            errorMessage = error.localizedDescription
        }
    }

    func purge() async {
        do {
            try await api.purgeCache(zoneID: zoneID)
            api.recordHistory(
                zoneID: zoneID,
                zoneName: zoneName,
                kind: "cache_purge_all",
                title: "清除全部缓存",
                detail: "\(zoneName)：已提交全部缓存清除。缓存清除不可恢复。",
                reversible: false
            )
            showToast("缓存已清除")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func showToast(_ message: String) {
        toast = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if toast == message {
                toast = nil
            }
        }
    }
}
