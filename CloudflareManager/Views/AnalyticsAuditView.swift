import SwiftUI

// MARK: - Zone 分析

@MainActor
final class ZoneAnalyticsViewModel: ObservableObject {
    @Published var days: Int = 7
    @Published var analytics: CFZoneAnalytics?
    @Published var isLoading = false
    @Published var errorMessage: String?

    let api: CloudflareAPI
    let zone: CFZone

    init(api: CloudflareAPI, zone: CFZone) {
        self.api = api
        self.zone = zone
    }

    var rangeTitle: String {
        switch days {
        case 1: return "24 小时"
        case 30: return "30 天"
        default: return "7 天"
        }
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            analytics = try await api.fetchZoneAnalytics(zoneID: zone.id, days: days)
            errorMessage = nil
        } catch {
            analytics = nil
            errorMessage = "分析读取失败（需要 Zone Analytics:Read；免费版明细窗口有限）：\(error.localizedDescription)"
        }
    }
}

struct ZoneAnalyticsView: View {
    @StateObject private var vm: ZoneAnalyticsViewModel

    init(api: CloudflareAPI, zone: CFZone) {
        _vm = StateObject(wrappedValue: ZoneAnalyticsViewModel(api: api, zone: zone))
    }

    var body: some View {
        List {
            Section {
                Picker("时间范围", selection: $vm.days) {
                    Text("24 小时").tag(1)
                    Text("7 天").tag(7)
                    Text("30 天").tag(30)
                }
                .pickerStyle(.segmented)
                .onChange(of: vm.days) { _ in
                    Task { await vm.load() }
                }
            }

            if vm.isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            } else if let error = vm.errorMessage {
                Section {
                    Batch4ErrorText(message: error)
                }
            } else if let analytics = vm.analytics {
                Section(header: Text("总览（\(vm.rangeTitle)）")) {
                    LazyVGrid(
                        columns: [GridItem(.flexible()), GridItem(.flexible())],
                        spacing: 10
                    ) {
                        metricCard("请求", Batch4Format.count(analytics.requests))
                        metricCard("带宽", Batch4Format.bytes(analytics.bytes))
                        metricCard("缓存命中率", hitRateText(analytics))
                        metricCard("唯一访客", Batch4Format.count(analytics.uniques))
                        metricCard("页面浏览", Batch4Format.count(analytics.pageViews))
                        metricCard("威胁拦截", Batch4Format.count(analytics.threats))
                    }
                    .padding(.vertical, 4)
                    if let note = analytics.breakdownNote {
                        Text(note).font(.caption2).foregroundColor(.orange)
                    }
                }

                Section(header: Text("请求趋势")) {
                    if analytics.trend.isEmpty {
                        Text("暂无趋势数据").font(.caption).foregroundColor(.secondary)
                    } else {
                        AnalyticsBarChart(points: analytics.trend)
                            .frame(height: 150)
                            .padding(.vertical, 4)
                        HStack {
                            Text(analytics.trend.first?.label ?? "")
                            Spacer()
                            Text("峰值 \(Batch4Format.count(analytics.trend.map { $0.requests }.max() ?? 0))")
                            Spacer()
                            Text(analytics.trend.last?.label ?? "")
                        }
                        .font(.caption2).foregroundColor(.secondary)
                    }
                }

                breakdownSection("状态码分布", items: analytics.statuses)
                breakdownSection("缓存状态", items: analytics.cacheStatuses)
                breakdownSection("国家 / 地区", items: analytics.countries)
                breakdownSection("热门路径", items: analytics.paths)
            }
        }
        .navigationTitle("分析 · \(vm.zone.name)")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .refreshable { await vm.load() }
        .task { await vm.load() }
        .onAppear {
            RemoteLog.shared.log(event: "page_view", detail: "zone_analytics")
        }
    }

    private func hitRateText(_ analytics: CFZoneAnalytics) -> String {
        guard let rate = analytics.cacheHitRate else { return "—" }
        return String(format: "%.1f%%", rate * 100)
    }

    private func metricCard(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundColor(.secondary)
            Text(value)
                .font(.title3.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.secondary.opacity(0.10))
        .cornerRadius(10)
    }

    @ViewBuilder
    private func breakdownSection(
        _ title: String,
        items: [CFAnalyticsBreakdownItem]
    ) -> some View {
        Section(header: Text(title)) {
            if items.isEmpty {
                Text("暂无数据（免费版明细窗口有限或该时段无流量）")
                    .font(.caption).foregroundColor(.secondary)
            }
            let maximum = max(1, items.map { $0.count }.max() ?? 1)
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(item.label)
                            .font(.caption)
                            .lineLimit(1)
                        Spacer()
                        Text(Batch4Format.count(item.count))
                            .font(.caption.weight(.semibold))
                    }
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.secondary.opacity(0.15))
                            Capsule()
                                .fill(CFTheme.orange)
                                .frame(
                                    width: max(
                                        3,
                                        proxy.size.width * CGFloat(item.count) / CGFloat(maximum)
                                    )
                                )
                        }
                    }
                    .frame(height: 6)
                }
                .padding(.vertical, 2)
            }
        }
    }
}

private struct AnalyticsBarChart: View {
    let points: [CFAnalyticsPoint]

    var body: some View {
        GeometryReader { proxy in
            let maximum = max(1, points.map { $0.requests }.max() ?? 1)
            let spacing: CGFloat = points.count > 40 ? 1 : 3
            let barWidth = max(
                2,
                (proxy.size.width - spacing * CGFloat(max(0, points.count - 1)))
                    / CGFloat(max(1, points.count))
            )
            HStack(alignment: .bottom, spacing: spacing) {
                ForEach(points) { point in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(CFTheme.orange)
                        .frame(
                            width: barWidth,
                            height: max(
                                2,
                                proxy.size.height * CGFloat(point.requests) / CGFloat(maximum)
                            )
                        )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }
}

// MARK: - 账号审计日志

@MainActor
final class AuditLogsViewModel: ObservableObject {
    @Published var logs: [CFAuditLog] = []
    @Published var page = 1
    @Published var hasMore = false
    @Published var isLoading = false
    @Published var errorMessage: String?

    let api: CloudflareAPI
    let accountID: String
    private let perPage = 50

    init(api: CloudflareAPI, accountID: String) {
        self.api = api
        self.accountID = accountID
    }

    func load(reset: Bool, actor: String, action: String) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        let nextPage = reset ? 1 : page + 1
        do {
            let fetched = try await api.fetchAuditLogs(
                accountID: accountID,
                page: nextPage,
                perPage: perPage,
                actorEmail: actor,
                actionType: action
            )
            if reset {
                logs = fetched
            } else {
                logs.append(contentsOf: fetched)
            }
            page = nextPage
            hasMore = fetched.count >= perPage
            errorMessage = nil
        } catch {
            errorMessage = "审计日志读取失败（需要 Account Audit Logs:Read）：\(error.localizedDescription)"
        }
    }
}

struct AuditLogsView: View {
    @StateObject private var vm: AuditLogsViewModel
    @State private var actorFilter = ""
    @State private var actionFilter = ""
    @State private var keyword = ""

    init(api: CloudflareAPI, accountID: String) {
        _vm = StateObject(wrappedValue: AuditLogsViewModel(api: api, accountID: accountID))
    }

    private var filtered: [CFAuditLog] {
        let query = keyword.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return vm.logs }
        return vm.logs.filter { log in
            [log.action?.type, log.resource?.type, log.resource?.id,
             log.actor?.email, log.interface]
                .compactMap { $0 }
                .joined(separator: " ")
                .lowercased()
                .contains(query)
        }
    }

    var body: some View {
        List {
            Section(header: Text("筛选")) {
                TextField("操作者邮箱（服务端筛选）", text: $actorFilter)
                    .keyboardType(.emailAddress)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("动作类型（服务端筛选，如 create/update/delete）", text: $actionFilter)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                TextField("当前页关键词（本地筛选）", text: $keyword)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                Button {
                    Task {
                        await vm.load(
                            reset: true,
                            actor: actorFilter,
                            action: actionFilter
                        )
                    }
                } label: {
                    Label("按筛选重新查询", systemImage: "magnifyingglass")
                }
            }

            Section(header: Text("审计日志（已加载 \(vm.logs.count)，第 \(vm.page) 页）")) {
                if let error = vm.errorMessage {
                    Batch4ErrorText(message: error)
                }
                if filtered.isEmpty && !vm.isLoading {
                    Text("暂无记录").font(.caption).foregroundColor(.secondary)
                }
                ForEach(filtered, id: \.uid) { log in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(log.action?.type ?? "未知动作")
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            Spacer()
                            if let success = log.action?.result {
                                StatusPill(
                                    text: success ? "成功" : "失败",
                                    color: success ? .green : .red
                                )
                            }
                        }
                        Text(resourceSummary(log))
                            .font(.caption).foregroundColor(.secondary)
                            .lineLimit(2)
                        Text(auditMeta(log))
                            .font(.caption2).foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                    .padding(.vertical, 2)
                }
                if vm.hasMore {
                    Button {
                        Task {
                            await vm.load(
                                reset: false,
                                actor: actorFilter,
                                action: actionFilter
                            )
                        }
                    } label: {
                        HStack {
                            Spacer()
                            if vm.isLoading {
                                ProgressView()
                            } else {
                                Text("加载下一页")
                            }
                            Spacer()
                        }
                    }
                    .disabled(vm.isLoading)
                }
            }
            if vm.isLoading && vm.logs.isEmpty {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .navigationTitle("审计日志")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .refreshable {
            await vm.load(reset: true, actor: actorFilter, action: actionFilter)
        }
        .task {
            await vm.load(reset: true, actor: "", action: "")
        }
        .onAppear {
            RemoteLog.shared.log(event: "page_view", detail: "audit_logs")
        }
    }

    private func resourceSummary(_ log: CFAuditLog) -> String {
        [log.resource?.type, log.resource?.id, log.interface]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    private func auditMeta(_ log: CFAuditLog) -> String {
        [log.whenText, log.actor?.email ?? log.actor?.id ?? ""]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}
