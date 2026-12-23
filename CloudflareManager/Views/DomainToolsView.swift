import SwiftUI

struct DomainTemplateItem: Identifiable {
    let draft: DNSRecordDraft
    var id: String { "\(draft.type)|\(draft.name)|\(draft.content)" }
    var line: String {
        "\(draft.type) \(draft.name) → \(draft.content)"
            + (draft.priority.map { "（优先级 \($0)）" } ?? "")
            + (draft.proxied == true ? "（橙云）" : "")
    }
}

struct PropagationResult: Identifiable {
    let resolver: String
    let values: [String]
    let error: String?
    var id: String { resolver }
}

@MainActor
final class DomainToolsViewModel: ObservableObject {
    @Published var records: [CFDNSRecord] = []
    @Published var zoneDetail: CFZoneDetail?
    @Published var registrar: CFJSONValue?
    @Published var registrarError: String?
    @Published var publicIPv4: String?
    @Published var publicIPv6: String?
    @Published var favorites: [CFDDNSFavorite] = CFDDNSFavoriteStore.load()
    @Published var propagation: [PropagationResult] = []
    @Published var dkimFound: [String] = []
    @Published var isLoading = false
    @Published var isWorking = false
    @Published var errorMessage: String?
    @Published var toast: String?

    let api: CloudflareAPI
    let zone: CFZone

    init(api: CloudflareAPI, zone: CFZone) {
        self.api = api
        self.zone = zone
    }

    var addressRecords: [CFDNSRecord] {
        records.filter { ["A", "AAAA"].contains($0.type.uppercased()) }
            .sorted { $0.name < $1.name }
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            records = try await api.fetchRecords(zoneID: zone.id)
            errorMessage = nil
        } catch {
            errorMessage = "DNS 读取失败：\(error.localizedDescription)"
        }
        do {
            zoneDetail = try await api.fetchZoneDetail(zoneID: zone.id)
        } catch {
            zoneDetail = nil
        }
        await loadRegistrar()
        await refreshPublicIP()
        await checkDKIM()
    }

    private func loadRegistrar() async {
        do {
            var accountID = zoneDetail?.account?.id ?? ""
            if accountID.isEmpty {
                accountID = try await api.fetchAccounts().first?.id ?? ""
            }
            guard !accountID.isEmpty else {
                registrarError = "未找到 Cloudflare 账户，无法读取 Registrar"
                return
            }
            let domains = try await api.fetchRegistrarDomains(accountID: accountID)
            registrar = domains.first {
                ($0.str("name") ?? $0.str("domain_name") ?? $0.str("domain")) == zone.name
            }
            registrarError = registrar == nil
                ? "Registrar 列表中没有此域名（可能在其他注册商注册）"
                : nil
        } catch {
            registrar = nil
            registrarError = "Registrar 读取失败（需要 Registrar:Read 权限）：\(error.localizedDescription)"
        }
    }

    func refreshPublicIP() async {
        async let v4 = Self.fetchPublicIP(version: 4)
        async let v6 = Self.fetchPublicIP(version: 6)
        publicIPv4 = await v4
        publicIPv6 = await v6
    }

    private static func fetchPublicIP(version: Int) async -> String? {
        let urls = version == 6
            ? ["https://api6.ipify.org?format=json", "https://api64.ipify.org?format=json"]
            : [
                "https://api.ipify.org?format=json",
                "https://api64.ipify.org?format=json",
                "https://icanhazip.com",
                "https://ifconfig.me/ip"
            ]
        for raw in urls {
            guard let url = URL(string: raw) else { continue }
            var request = URLRequest(url: url)
            request.timeoutInterval = 8
            request.setValue("CF-Manager", forHTTPHeaderField: "User-Agent")
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let text = String(data: data, encoding: .utf8) else {
                continue
            }
            var candidate = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let jsonData = candidate.data(using: .utf8),
               let object = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
               let ip = object["ip"] as? String {
                candidate = ip
            }
            let isV6 = candidate.contains(":")
            if version == 6 && isV6 { return candidate }
            if version == 4 && !isV6 && candidate.split(separator: ".").count == 4 {
                return candidate
            }
        }
        return nil
    }

    func isFavorite(_ record: CFDNSRecord) -> Bool {
        favorites.contains { $0.zoneID == zone.id && $0.recordID == record.id }
    }

    func toggleFavorite(_ record: CFDNSRecord) {
        if isFavorite(record) {
            favorites.removeAll { $0.zoneID == zone.id && $0.recordID == record.id }
        } else {
            favorites.append(CFDDNSFavorite(
                zoneID: zone.id,
                zoneName: zone.name,
                recordID: record.id,
                recordName: record.name,
                recordType: record.type
            ))
        }
        CFDDNSFavoriteStore.save(favorites)
    }

    private func snapshotHistory(kind: String, title: String, detail: String, snapshot: [DNSRecordSnapshot]?) {
        api.recordHistory(
            zoneID: zone.id,
            zoneName: zone.name,
            kind: kind,
            title: title,
            detail: detail,
            reversible: snapshot != nil,
            snapshot: snapshot
        )
    }

    func updateRecordIP(_ record: CFDNSRecord, to ip: String) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        let snapshot = await api.dnsSnapshot(zoneID: zone.id)
        do {
            let draft = DNSRecordDraft(
                type: record.type,
                name: record.name,
                content: ip,
                ttl: record.ttl,
                proxied: record.proxied,
                priority: record.priority
            )
            let updated = try await api.updateRecord(zoneID: zone.id, recordID: record.id, draft: draft)
            snapshotHistory(
                kind: "ddns",
                title: "DDNS 更新 \(record.name)",
                detail: "\(record.type) 记录已更新并回读确认",
                snapshot: snapshot
            )
            records = try await api.fetchRecords(zoneID: zone.id)
            showToast(updated.content == ip ? "DDNS 已更新" : "已提交，请下拉刷新确认")
        } catch {
            errorMessage = "DDNS 更新失败：\(error.localizedDescription)"
        }
    }

    func updateAllFavorites() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        await refreshPublicIP()
        let snapshot = await api.dnsSnapshot(zoneID: zone.id)
        var succeeded = 0
        var failed = 0
        var skipped = 0
        let currentFavorites = favorites
        for favorite in currentFavorites {
            do {
                let zoneRecords = favorite.zoneID == zone.id
                    ? records
                    : try await api.fetchRecords(zoneID: favorite.zoneID)
                guard let record = zoneRecords.first(where: { $0.id == favorite.recordID }) else {
                    failed += 1
                    continue
                }
                let target = record.type.uppercased() == "AAAA" ? publicIPv6 : publicIPv4
                guard let target = target else {
                    skipped += 1
                    continue
                }
                if record.content == target {
                    skipped += 1
                    continue
                }
                _ = try await api.updateRecord(
                    zoneID: favorite.zoneID,
                    recordID: record.id,
                    draft: DNSRecordDraft(
                        type: record.type,
                        name: record.name,
                        content: target,
                        ttl: record.ttl,
                        proxied: record.proxied,
                        priority: record.priority
                    )
                )
                succeeded += 1
            } catch {
                failed += 1
            }
        }
        snapshotHistory(
            kind: "ddns",
            title: "DDNS 常用记录一键更新",
            detail: "成功 \(succeeded)，跳过 \(skipped)，失败 \(failed)",
            snapshot: snapshot
        )
        records = (try? await api.fetchRecords(zoneID: zone.id)) ?? records
        showToast("DDNS 完成：成功 \(succeeded)，跳过 \(skipped)，失败 \(failed)")
        RemoteLog.shared.log(
            event: "ddns_favorites_updated",
            count: succeeded,
            detail: "skipped=\(skipped) failed=\(failed)"
        )
    }

    func batchSwitchIP(records selected: [CFDNSRecord], newIP: String) async {
        guard !isWorking, !selected.isEmpty else { return }
        isWorking = true
        defer { isWorking = false }
        let snapshot = await api.dnsSnapshot(zoneID: zone.id)
        var results: [String] = []
        for record in selected {
            do {
                _ = try await api.updateRecord(
                    zoneID: zone.id,
                    recordID: record.id,
                    draft: DNSRecordDraft(
                        type: record.type,
                        name: record.name,
                        content: newIP,
                        ttl: record.ttl,
                        proxied: record.proxied,
                        priority: record.priority
                    )
                )
                results.append("\(record.name)：成功")
            } catch {
                results.append("\(record.name)：失败 \(error.localizedDescription)")
            }
        }
        snapshotHistory(
            kind: "dns_batch_ip",
            title: "批量切换 IP（\(selected.count) 条）",
            detail: results.joined(separator: "；"),
            snapshot: snapshot
        )
        records = (try? await api.fetchRecords(zoneID: zone.id)) ?? records
        showToast("批量切换完成，共 \(selected.count) 条，详情见操作历史")
    }

    func templateStatus(_ item: DomainTemplateItem) -> String {
        let draft = item.draft
        let sameNameType = records.filter {
            $0.type.uppercased() == draft.type.uppercased()
                && $0.name.lowercased() == draft.name.lowercased()
        }
        if sameNameType.contains(where: {
            $0.content.lowercased() == draft.content.lowercased()
                && $0.priority == draft.priority
        }) {
            return "已存在，跳过"
        }
        // TXT/MX 可多条共存；A/AAAA/CNAME 同名不同值视为冲突。
        if ["A", "AAAA", "CNAME"].contains(draft.type.uppercased()), !sameNameType.isEmpty {
            // GitHub Pages 根域需要 4 条 A，模板内多条不算冲突由调用方整批预览说明；
            // 与现有记录不同值时仍标记冲突，避免静默覆盖。
            return "冲突：已有 \(sameNameType.map { $0.content }.joined(separator: ", "))，跳过"
        }
        return "新增"
    }

    func applyTemplate(items: [DomainTemplateItem]) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        let snapshot = await api.dnsSnapshot(zoneID: zone.id)
        var added = 0
        var skipped = 0
        var failed: [String] = []
        for item in items {
            let status = templateStatus(item)
            if status != "新增" {
                skipped += 1
                continue
            }
            do {
                _ = try await api.createRecord(zoneID: zone.id, draft: item.draft)
                added += 1
                records = (try? await api.fetchRecords(zoneID: zone.id)) ?? records
            } catch {
                failed.append("\(item.draft.type) \(item.draft.name)：\(error.localizedDescription)")
            }
        }
        snapshotHistory(
            kind: "dns_template",
            title: "应用域名模板",
            detail: "新增 \(added)，跳过 \(skipped)，失败 \(failed.count)",
            snapshot: snapshot
        )
        records = (try? await api.fetchRecords(zoneID: zone.id)) ?? records
        if failed.isEmpty {
            showToast("模板完成：新增 \(added)，跳过 \(skipped)")
        } else {
            errorMessage = "模板部分失败：\n" + failed.joined(separator: "\n")
        }
    }

    // MARK: 邮箱体检

    var mailCheckLines: [(ok: Bool, text: String)] {
        var lines: [(Bool, String)] = []
        let mx = records.filter { $0.type.uppercased() == "MX" && isRoot($0.name) }
        lines.append((!mx.isEmpty, mx.isEmpty
            ? "MX：根域没有 MX 记录，收不到邮件"
            : "MX：\(mx.count) 条（\(mx.map { $0.content }.joined(separator: ", "))）"))
        let txt = records.filter { $0.type.uppercased() == "TXT" && isRoot($0.name) }
        let spf = txt.filter { $0.content.lowercased().contains("v=spf1") }
        if spf.isEmpty {
            lines.append((false, "SPF：没有 v=spf1 TXT，发信容易进垃圾箱"))
        } else if spf.count > 1 {
            lines.append((false, "SPF：发现 \(spf.count) 条 v=spf1，应合并为一条"))
        } else {
            let value = spf[0].content
            let hasAll = value.contains("-all") || value.contains("~all") || value.contains("?all")
            lines.append((hasAll, hasAll ? "SPF：已配置 \(value)" : "SPF：缺少 -all/~all 结尾：\(value)"))
        }
        let dmarc = records.filter {
            $0.type.uppercased() == "TXT" && $0.name.lowercased() == "_dmarc.\(zone.name.lowercased())"
        }
        if dmarc.isEmpty {
            lines.append((false, "DMARC：没有 _dmarc TXT"))
        } else {
            let value = dmarc[0].content
            lines.append((value.lowercased().contains("v=dmarc1"),
                          value.lowercased().contains("v=dmarc1")
                            ? "DMARC：已配置 \(value)"
                            : "DMARC：记录存在但缺少 v=DMARC1：\(value)"))
        }
        lines.append((!dkimFound.isEmpty, dkimFound.isEmpty
            ? "DKIM：常见选择器未查到（default/google/selector1/selector2/k1/mail），自定义选择器需在模板里填写核对"
            : "DKIM：查到选择器 \(dkimFound.joined(separator: ", "))"))
        return lines
    }

    private func isRoot(_ name: String) -> Bool {
        name == "@" || name.lowercased() == zone.name.lowercased()
    }

    func checkDKIM() async {
        let selectors = ["default", "google", "selector1", "selector2", "k1", "mail"]
        var found: [String] = []
        for selector in selectors {
            let values = await Self.dohQuery(
                resolver: "https://cloudflare-dns.com/dns-query",
                name: "\(selector)._domainkey.\(zone.name)",
                type: "TXT"
            )
            if values.values.contains(where: { $0.lowercased().contains("v=dkim1") || $0.lowercased().contains("p=") }) {
                found.append(selector)
            }
        }
        dkimFound = found
    }

    // MARK: 传播检测

    func checkPropagation(name: String, type: String) async {
        let resolvers: [(String, String)] = [
            ("Cloudflare 1.1.1.1", "https://cloudflare-dns.com/dns-query"),
            ("Google 8.8.8.8", "https://dns.google/resolve"),
            ("Quad9", "https://dns.quad9.net:5053/dns-query"),
            ("AdGuard", "https://dns.adguard-dns.com/resolve")
        ]
        var results: [PropagationResult] = []
        for (label, endpoint) in resolvers {
            let result = await Self.dohQuery(resolver: endpoint, name: name, type: type)
            results.append(PropagationResult(
                resolver: label,
                values: result.values,
                error: result.error
            ))
        }
        propagation = results
    }

    static func dohQuery(
        resolver: String,
        name: String,
        type: String
    ) async -> (values: [String], error: String?) {
        let encodedName = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? name
        guard let url = URL(string: "\(resolver)?name=\(encodedName)&type=\(type)") else {
            return ([], "地址无效")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("application/dns-json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return ([], "HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")
            }
            guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return ([], "返回不是 JSON")
            }
            let answers = object["Answer"] as? [[String: Any]] ?? []
            let values = answers.compactMap { $0["data"] as? String }
            return (values, values.isEmpty ? "无记录" : nil)
        } catch {
            return ([], error.localizedDescription)
        }
    }

    func showToast(_ message: String) {
        toast = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if toast == message { toast = nil }
        }
    }
}


private struct DomainConfirmRequest: Identifiable {
    let id = UUID()
    let title: String
    let lines: [String]
    let confirmTitle: String
    let action: () -> Void
}

struct DomainToolsView: View {
    @StateObject private var vm: DomainToolsViewModel
    @State private var confirmRequest: DomainConfirmRequest?

    @State private var batchOldIP = ""
    @State private var batchNewIP = ""
    @State private var batchSelected: Set<String> = []

    @State private var vpsHost = "vps"
    @State private var vpsIPv4 = ""
    @State private var vpsIPv6 = ""
    @State private var vpsProxied = false

    @State private var githubHost = "www"
    @State private var githubUser = ""
    @State private var githubIPv6 = false

    @State private var mailMXHost = ""
    @State private var mailMXPriority = "10"
    @State private var mailSPFInclude = ""
    @State private var mailDMARCPolicy = "none"
    @State private var mailDMARCRua = ""
    @State private var dkimSelector = ""
    @State private var dkimValue = ""

    @State private var propagationName = ""
    @State private var propagationType = "A"
    @State private var propagationExpected = ""

    init(api: CloudflareAPI, zone: CFZone) {
        _vm = StateObject(wrappedValue: DomainToolsViewModel(api: api, zone: zone))
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )
    }

    private var batchMatches: [CFDNSRecord] {
        let old = batchOldIP.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !old.isEmpty else { return [] }
        return vm.records.filter {
            $0.type.uppercased() == "A" && $0.content == old
        }
    }

    var body: some View {
        List {
            assetSection
            ddnsSection
            batchSection
            templateSection
            mailSection
            propagationSection
        }
        .navigationTitle("域名工具 · \(vm.zone.name)")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .refreshable { await vm.load() }
        .task {
            await vm.load()
            if vpsIPv4.isEmpty { vpsIPv4 = vm.publicIPv4 ?? "" }
            if vpsIPv6.isEmpty { vpsIPv6 = vm.publicIPv6 ?? "" }
            if propagationName.isEmpty { propagationName = vm.zone.name }
        }
        .cfToast(vm.toast)
        .alert("操作失败", isPresented: errorBinding) {
            Button("好", role: .cancel) {}
        } message: {
            Text(vm.errorMessage ?? "")
        }
        .sheet(item: $confirmRequest) { request in
            Batch4ConfirmView(
                title: request.title,
                lines: request.lines,
                confirmTitle: request.confirmTitle,
                destructive: false
            ) {
                request.action()
            }
        }
        .onAppear {
            RemoteLog.shared.log(event: "page_view", detail: "domain_tools")
        }
    }

    private var assetSection: some View {
        Section(header: Text("域名资产")) {
            if let detail = vm.zoneDetail {
                Batch4InfoLine(title: "状态", value: "\(detail.status ?? vm.zone.status)\(detail.paused == true ? "（已暂停）" : "")")
                Batch4InfoLine(title: "套餐", value: detail.plan?.name ?? "未知")
                Batch4InfoLine(title: "创建时间", value: Batch4Format.datePrefix(detail.createdOn))
                Batch4InfoLine(title: "NS", value: (detail.nameServers ?? []).joined(separator: "\n"))
                if let original = detail.originalNameServers, !original.isEmpty {
                    Batch4InfoLine(title: "原 NS", value: original.joined(separator: "\n"))
                }
            } else {
                Text(vm.isLoading ? "读取中…" : "Zone 详情读取失败，需要 Zone:Read 权限")
                    .font(.caption).foregroundColor(.secondary)
            }
            if let registrar = vm.registrar {
                let expiry = registrar.str("expires_at") ?? registrar.str("expires_on")
                    ?? registrar.str("expiration_date")
                Batch4InfoLine(
                    title: "到期日",
                    value: Batch4Format.datePrefix(expiry)
                        + (Batch4Format.daysUntil(expiry).map { "（还剩 \($0) 天）" } ?? "")
                )
                Batch4InfoLine(
                    title: "自动续费",
                    value: (registrar.bool("auto_renew") ?? registrar.bool("auto_renewal")) == true ? "已开启" : "未开启/未知"
                )
                Batch4InfoLine(
                    title: "锁定",
                    value: (registrar.bool("locked") ?? registrar.bool("transfer_lock")) == true ? "已锁定" : "未锁定/未知"
                )
                Batch4InfoLine(title: "注册状态", value: registrar.str("status") ?? "未知")
            } else if let error = vm.registrarError {
                Batch4ErrorText(message: error)
            }
        }
    }

    private var ddnsSection: some View {
        Section(header: Text("DDNS（当前公网 IP）")) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("IPv4：\(vm.publicIPv4 ?? "未获取到")")
                    Text("IPv6：\(vm.publicIPv6 ?? "未获取到")")
                }
                .font(.caption)
                Spacer()
                Button("重新获取") {
                    Task { await vm.refreshPublicIP() }
                }
                .font(.caption)
            }
            if vm.addressRecords.isEmpty {
                Text("没有 A/AAAA 记录").font(.caption).foregroundColor(.secondary)
            }
            ForEach(vm.addressRecords) { record in
                HStack(spacing: 8) {
                    Button {
                        vm.toggleFavorite(record)
                    } label: {
                        Image(systemName: vm.isFavorite(record) ? "star.fill" : "star")
                            .foregroundColor(vm.isFavorite(record) ? .yellow : .secondary)
                    }
                    .buttonStyle(.plain)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(record.type) \(record.name)")
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                        Text(record.content)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("更新") {
                        confirmDDNS(record)
                    }
                    .font(.caption.weight(.semibold))
                    .disabled(vm.isWorking || targetIP(for: record) == nil || targetIP(for: record) == record.content)
                }
                .padding(.vertical, 2)
            }
            Button {
                confirmRequest = DomainConfirmRequest(
                    title: "一键更新常用 DDNS",
                    lines: vm.favorites.map { "\($0.recordType) \($0.recordName)（\($0.zoneName)）→ 当前公网 IP" },
                    confirmTitle: "全部更新"
                ) {
                    Task { await vm.updateAllFavorites() }
                }
            } label: {
                Label("一键更新常用记录（\(vm.favorites.count)）", systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(vm.favorites.isEmpty || vm.isWorking)
            Text("点星标保存常用记录；更新前自动保存 DNS 快照，可在操作历史恢复。")
                .font(.caption2).foregroundColor(.secondary)
        }
    }

    private func targetIP(for record: CFDNSRecord) -> String? {
        record.type.uppercased() == "AAAA" ? vm.publicIPv6 : vm.publicIPv4
    }

    private func confirmDDNS(_ record: CFDNSRecord) {
        guard let target = targetIP(for: record) else { return }
        confirmRequest = DomainConfirmRequest(
            title: "确认 DDNS 更新",
            lines: ["\(record.type) \(record.name)", "\(record.content) → \(target)", "更新前保存 DNS 快照"],
            confirmTitle: "确认更新"
        ) {
            Task { await vm.updateRecordIP(record, to: target) }
        }
    }

    private var batchSection: some View {
        Section(header: Text("批量切换 IP")) {
            TextField("旧 IPv4", text: $batchOldIP)
                .keyboardType(.decimalPad)
                .autocapitalization(.none)
                .disableAutocorrection(true)
            TextField("新 IPv4", text: $batchNewIP)
                .keyboardType(.decimalPad)
                .autocapitalization(.none)
                .disableAutocorrection(true)
            if !batchOldIP.isEmpty {
                Text("匹配 \(batchMatches.count) 条 A 记录")
                    .font(.caption).foregroundColor(.secondary)
                ForEach(batchMatches) { record in
                    HStack {
                        Image(systemName: batchSelected.contains(record.id) ? "checkmark.circle.fill" : "circle")
                            .foregroundColor(batchSelected.contains(record.id) ? CFTheme.orange : .secondary)
                        Text(record.name).font(.subheadline)
                        Spacer()
                        Text(record.content).font(.caption).foregroundColor(.secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if batchSelected.contains(record.id) {
                            batchSelected.remove(record.id)
                        } else {
                            batchSelected.insert(record.id)
                        }
                    }
                }
            }
            Button("预览并批量更新") {
                let selected = batchMatches.filter { batchSelected.contains($0.id) }
                let newIP = batchNewIP.trimmingCharacters(in: .whitespacesAndNewlines)
                confirmRequest = DomainConfirmRequest(
                    title: "确认批量切换 IP",
                    lines: selected.map { "A \($0.name)：\($0.content) → \(newIP)" }
                        + ["更新前保存 DNS 快照，逐项结果写入操作历史"],
                    confirmTitle: "批量更新 \(selected.count) 条"
                ) {
                    Task { await vm.batchSwitchIP(records: selected, newIP: newIP) }
                }
            }
            .disabled(batchSelected.isEmpty || batchNewIP.trimmingCharacters(in: .whitespaces).isEmpty || vm.isWorking)
            .onChange(of: batchOldIP) { _ in
                batchSelected = Set(batchMatches.map { $0.id })
            }
        }
    }

    private var templateSection: some View {
        Section(header: Text("一键模板（先预览，冲突跳过不覆盖）")) {
            Text("VPS 子域名").font(.subheadline.weight(.semibold))
            TextField("子域名，如 vps（@ 为根域）", text: $vpsHost)
                .autocapitalization(.none).disableAutocorrection(true)
            TextField("IPv4（可空）", text: $vpsIPv4)
                .keyboardType(.decimalPad).autocapitalization(.none).disableAutocorrection(true)
            TextField("IPv6（可空）", text: $vpsIPv6)
                .autocapitalization(.none).disableAutocorrection(true)
            Toggle("橙云代理", isOn: $vpsProxied)
            Button("预览 VPS 模板") { previewTemplate(vpsTemplateItems(), title: "VPS 模板预览") }
                .disabled(vpsTemplateItems().isEmpty)

            Divider()
            Text("GitHub Pages").font(.subheadline.weight(.semibold))
            TextField("主机名，如 www 或 @", text: $githubHost)
                .autocapitalization(.none).disableAutocorrection(true)
            TextField("GitHub 用户名", text: $githubUser)
                .autocapitalization(.none).disableAutocorrection(true)
            Toggle("同时添加官方 IPv6（根域）", isOn: $githubIPv6)
            Button("预览 GitHub Pages 模板") {
                previewTemplate(githubTemplateItems(), title: "GitHub Pages 模板预览")
            }
            .disabled(githubTemplateItems().isEmpty)

            Divider()
            Text("邮箱基础记录").font(.subheadline.weight(.semibold))
            TextField("MX 主机，如 mail.example.com（可空）", text: $mailMXHost)
                .autocapitalization(.none).disableAutocorrection(true)
            TextField("MX 优先级", text: $mailMXPriority)
                .keyboardType(.numberPad)
            TextField("SPF include，如 _spf.google.com（可空）", text: $mailSPFInclude)
                .autocapitalization(.none).disableAutocorrection(true)
            Picker("DMARC 策略", selection: $mailDMARCPolicy) {
                Text("none（观察）").tag("none")
                Text("quarantine").tag("quarantine")
                Text("reject").tag("reject")
            }
            TextField("DMARC 报告邮箱 rua（可空）", text: $mailDMARCRua)
                .keyboardType(.emailAddress).autocapitalization(.none).disableAutocorrection(true)
            TextField("DKIM 选择器（可空）", text: $dkimSelector)
                .autocapitalization(.none).disableAutocorrection(true)
            TextField("DKIM TXT 值（可空）", text: $dkimValue)
                .autocapitalization(.none).disableAutocorrection(true)
            Button("预览邮箱模板") { previewTemplate(mailTemplateItems(), title: "邮箱模板预览") }
                .disabled(mailTemplateItems().isEmpty)
        }
    }

    private func fullName(_ host: String) -> String {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "@" || trimmed.isEmpty { return vm.zone.name }
        if trimmed.lowercased().hasSuffix(vm.zone.name.lowercased()) { return trimmed }
        return "\(trimmed).\(vm.zone.name)"
    }

    private func vpsTemplateItems() -> [DomainTemplateItem] {
        var items: [DomainTemplateItem] = []
        let name = fullName(vpsHost)
        let v4 = vpsIPv4.trimmingCharacters(in: .whitespacesAndNewlines)
        let v6 = vpsIPv6.trimmingCharacters(in: .whitespacesAndNewlines)
        if !v4.isEmpty {
            items.append(DomainTemplateItem(draft: DNSRecordDraft(
                type: "A", name: name, content: v4, ttl: 1, proxied: vpsProxied, priority: nil
            )))
        }
        if !v6.isEmpty {
            items.append(DomainTemplateItem(draft: DNSRecordDraft(
                type: "AAAA", name: name, content: v6, ttl: 1, proxied: vpsProxied, priority: nil
            )))
        }
        return items
    }

    private func githubTemplateItems() -> [DomainTemplateItem] {
        let user = githubUser.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty else { return [] }
        let host = githubHost.trimmingCharacters(in: .whitespacesAndNewlines)
        if host != "@" && !host.isEmpty {
            return [DomainTemplateItem(draft: DNSRecordDraft(
                type: "CNAME", name: fullName(host), content: "\(user).github.io",
                ttl: 1, proxied: false, priority: nil
            ))]
        }
        var items = ["185.199.108.153", "185.199.109.153", "185.199.110.153", "185.199.111.153"]
            .map {
                DomainTemplateItem(draft: DNSRecordDraft(
                    type: "A", name: vm.zone.name, content: $0, ttl: 1, proxied: false, priority: nil
                ))
            }
        if githubIPv6 {
            items += ["2606:50c0:8000::153", "2606:50c0:8001::153",
                      "2606:50c0:8002::153", "2606:50c0:8003::153"]
                .map {
                    DomainTemplateItem(draft: DNSRecordDraft(
                        type: "AAAA", name: vm.zone.name, content: $0, ttl: 1, proxied: false, priority: nil
                    ))
                }
        }
        return items
    }

    private func mailTemplateItems() -> [DomainTemplateItem] {
        var items: [DomainTemplateItem] = []
        let mx = mailMXHost.trimmingCharacters(in: .whitespacesAndNewlines)
        if !mx.isEmpty {
            items.append(DomainTemplateItem(draft: DNSRecordDraft(
                type: "MX", name: vm.zone.name, content: mx, ttl: 1,
                proxied: false, priority: Int(mailMXPriority) ?? 10
            )))
        }
        let include = mailSPFInclude.trimmingCharacters(in: .whitespacesAndNewlines)
        if !include.isEmpty {
            items.append(DomainTemplateItem(draft: DNSRecordDraft(
                type: "TXT", name: vm.zone.name,
                content: "v=spf1 include:\(include) -all",
                ttl: 1, proxied: false, priority: nil
            )))
        }
        var dmarc = "v=DMARC1; p=\(mailDMARCPolicy)"
        let rua = mailDMARCRua.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rua.isEmpty { dmarc += "; rua=mailto:\(rua)" }
        items.append(DomainTemplateItem(draft: DNSRecordDraft(
            type: "TXT", name: "_dmarc.\(vm.zone.name)", content: dmarc,
            ttl: 1, proxied: false, priority: nil
        )))
        let selector = dkimSelector.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = dkimValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !selector.isEmpty && !value.isEmpty {
            items.append(DomainTemplateItem(draft: DNSRecordDraft(
                type: "TXT", name: "\(selector)._domainkey.\(vm.zone.name)",
                content: value, ttl: 1, proxied: false, priority: nil
            )))
        }
        return items
    }

    private func previewTemplate(_ items: [DomainTemplateItem], title: String) {
        confirmRequest = DomainConfirmRequest(
            title: title,
            lines: items.map { "\($0.line)\n状态：\(vm.templateStatus($0))" }
                + ["只新增标记为「新增」的记录；已存在/冲突跳过，不覆盖。应用前保存快照。"],
            confirmTitle: "应用模板"
        ) {
            Task { await vm.applyTemplate(items: items) }
        }
    }

    private var mailSection: some View {
        Section(header: Text("邮箱体检")) {
            ForEach(Array(vm.mailCheckLines.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: line.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundColor(line.ok ? .green : .orange)
                    Text(line.text)
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Button("重新体检") {
                Task {
                    await vm.load()
                }
            }
            .font(.caption)
        }
    }

    private var propagationSection: some View {
        Section(header: Text("DNS 传播检测（公共 DoH）")) {
            TextField("记录名", text: $propagationName)
                .autocapitalization(.none).disableAutocorrection(true)
            Picker("类型", selection: $propagationType) {
                ForEach(["A", "AAAA", "CNAME", "MX", "TXT", "NS"], id: \.self) {
                    Text($0).tag($0)
                }
            }
            TextField("期望值（可空，用于对比）", text: $propagationExpected)
                .autocapitalization(.none).disableAutocorrection(true)
            Button("开始检测") {
                Task {
                    await vm.checkPropagation(
                        name: propagationName.trimmingCharacters(in: .whitespacesAndNewlines),
                        type: propagationType
                    )
                }
            }
            .disabled(propagationName.trimmingCharacters(in: .whitespaces).isEmpty)
            ForEach(vm.propagation) { result in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(result.resolver).font(.subheadline.weight(.medium))
                        Spacer()
                        if !propagationExpected.isEmpty {
                            let matched = result.values.contains {
                                $0.lowercased().contains(propagationExpected.lowercased())
                            }
                            StatusPill(
                                text: matched ? "已生效" : "未生效",
                                color: matched ? .green : .orange
                            )
                        }
                    }
                    Text(result.values.isEmpty
                         ? (result.error ?? "无记录")
                         : result.values.joined(separator: "\n"))
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                }
                .padding(.vertical, 2)
            }
        }
    }
}
