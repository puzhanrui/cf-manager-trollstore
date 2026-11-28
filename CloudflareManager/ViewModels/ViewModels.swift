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

    init(api: CloudflareAPI, zoneID: String) {
        self.api = api
        self.zoneID = zoneID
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
        do {
            try await api.deleteRecord(zoneID: zoneID, recordID: record.id)
            records.removeAll { $0.id == record.id }
            showToast("已删除 \(record.name)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func purge() async {
        do {
            try await api.purgeCache(zoneID: zoneID)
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
