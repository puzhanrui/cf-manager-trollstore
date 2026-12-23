import SwiftUI

@MainActor
final class WorkersViewModel: ObservableObject {
    @Published var accounts: [CFAccountInfo] = []
    @Published var selectedAccountID: String?
    @Published var workers: [CFWorkerScript] = []
    @Published var routes: [WorkerRouteScope] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var toast: String?

    let api: CloudflareAPI

    init(api: CloudflareAPI) {
        self.api = api
    }

    var selectedAccount: CFAccountInfo? {
        accounts.first { $0.id == selectedAccountID }
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            if accounts.isEmpty {
                accounts = try await api.fetchAccounts()
                if selectedAccountID == nil || !accounts.contains(where: { $0.id == selectedAccountID }) {
                    selectedAccountID = accounts.first?.id
                }
            }
            guard let accountID = selectedAccountID else {
                workers = []
                routes = []
                return
            }
            async let fetchedWorkers = api.fetchWorkers(accountID: accountID)
            async let fetchedZones = api.fetchZones()
            let (w, zones) = try await (fetchedWorkers, fetchedZones)

            var allRoutes: [WorkerRouteScope] = []
            for zone in zones {
                let zoneRoutes = try await api.fetchRoutes(zoneID: zone.id)
                for route in zoneRoutes {
                    allRoutes.append(WorkerRouteScope(
                        zoneID: zone.id,
                        zoneName: zone.name,
                        route: route
                    ))
                }
            }
            workers = w
            routes = allRoutes
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func switchAccount(_ id: String) async {
        selectedAccountID = id
        await load()
    }

    func routeCount(for worker: CFWorkerScript) -> Int {
        routes.filter { $0.route.script == worker.id }.count
    }

    func deleteWorker(_ worker: CFWorkerScript) async {
        guard let accountID = selectedAccountID else { return }
        do {
            try await api.deleteWorker(accountID: accountID, scriptName: worker.id)
            workers.removeAll { $0.id == worker.id }
            api.recordHistory(
                kind: "worker_delete",
                title: "删除 Worker",
                detail: "已删除 Worker「\(worker.id)」。脚本删除不可恢复，历史中不保存源码。",
                reversible: false
            )
            showToast("已删除 \(worker.id)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// 保存源码：先读现有设置，保留 bindings / compatibility_date，再上传新源码。
    func saveSource(worker: CFWorkerScript, source: String) async -> Bool {
        guard let accountID = selectedAccountID else { return false }
        do {
            let settings = try await api.fetchWorkerSettings(
                accountID: accountID,
                scriptName: worker.id
            )
            try await api.updateWorkerSource(
                accountID: accountID,
                scriptName: worker.id,
                source: source,
                settings: settings
            )
            showToast("源码已保存并部署")
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func addRoute(zoneID: String, zoneName: String, pattern: String, script: String) async {
        do {
            let created = try await api.createRoute(zoneID: zoneID, pattern: pattern, script: script)
            routes.append(WorkerRouteScope(zoneID: zoneID, zoneName: zoneName, route: created))
            showToast("路由已启用")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteRoute(_ scope: WorkerRouteScope) async {
        do {
            try await api.deleteRoute(zoneID: scope.zoneID, routeID: scope.route.id)
            routes.removeAll { $0.route.id == scope.route.id }
            showToast("路由已删除（Worker 已停用）")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func showToast(_ message: String) {
        toast = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if toast == message { toast = nil }
        }
    }
}
