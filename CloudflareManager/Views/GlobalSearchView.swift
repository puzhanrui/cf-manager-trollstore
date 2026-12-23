import SwiftUI

struct GlobalSearchResult: Identifiable {
    let id = UUID()
    let kind: String
    let title: String
    let subtitle: String
    let accountName: String
}

@MainActor
final class GlobalSearchViewModel: ObservableObject {
    @Published var results: [GlobalSearchResult] = []
    @Published var errors: [String] = []
    @Published var isSearching = false
    @Published var progressText = ""
    @Published var hasSearched = false

    func search(query rawQuery: String, accounts: [CFAccount]) async {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, !isSearching else { return }
        let started = Date()
        isSearching = true
        hasSearched = true
        results = []
        errors = []
        defer {
            isSearching = false
            progressText = ""
        }

        func matches(_ values: [String?]) -> Bool {
            values.compactMap { $0 }.contains {
                $0.localizedCaseInsensitiveContains(query)
            }
        }

        for account in accounts {
            guard let api = account.api else {
                errors.append("\(account.displayName)：凭证不完整，已跳过")
                continue
            }
            progressText = "正在搜索 \(account.displayName)…"

            var zones: [CFZone] = []
            do {
                zones = try await api.fetchZones()
                for zone in zones where matches([zone.name, zone.status]) {
                    results.append(GlobalSearchResult(
                        kind: "域名",
                        title: zone.name,
                        subtitle: zone.paused ? "已暂停" : zone.status,
                        accountName: account.displayName
                    ))
                }
            } catch {
                errors.append("\(account.displayName) 域名：\(error.localizedDescription)")
            }

            for zone in zones {
                if results.count >= 500 { break }
                do {
                    let records = try await api.fetchRecords(zoneID: zone.id)
                    for record in records where matches([record.name, record.type, record.content]) {
                        results.append(GlobalSearchResult(
                            kind: "DNS \(record.type)",
                            title: record.name,
                            subtitle: "\(zone.name) · \(record.content)",
                            accountName: account.displayName
                        ))
                        if results.count >= 500 { break }
                    }
                } catch {
                    errors.append("\(account.displayName) / \(zone.name) DNS：\(error.localizedDescription)")
                }
            }

            for zone in zones {
                if results.count >= 500 { break }
                do {
                    let rules = try await api.fetchEmailRules(zoneID: zone.id)
                    for rule in rules {
                        let matcherValues = rule.list("matchers").compactMap { $0.str("value") }
                        let destinations = rule.list("actions")
                            .flatMap { $0.list("value") }
                            .compactMap { $0.stringValue }
                        if matches([rule.str("name")] + matcherValues + destinations) {
                            let maskedMatcher = matcherValues.first
                                .map { EmailRoutingViewModel.maskedEmail($0) } ?? ""
                            results.append(GlobalSearchResult(
                                kind: "Email 规则",
                                title: rule.str("name") ?? maskedMatcher,
                                subtitle: "\(zone.name) · \(maskedMatcher) · \(rule.bool("enabled") == false ? "停用" : "启用")",
                                accountName: account.displayName
                            ))
                        }
                    }
                } catch {
                    // 未启用 Email Routing 的域名很多，失败不逐个刷屏。
                }
            }

            do {
                let cloudflareAccounts = try await api.fetchAccounts()
                for cloudflareAccount in cloudflareAccounts {
                    do {
                        let workers = try await api.fetchWorkers(accountID: cloudflareAccount.id)
                        for worker in workers where matches([worker.id, worker.displayName]) {
                            results.append(GlobalSearchResult(
                                kind: "Worker",
                                title: worker.displayName,
                                subtitle: cloudflareAccount.name,
                                accountName: account.displayName
                            ))
                        }
                    } catch {
                        errors.append("\(account.displayName) Workers：\(error.localizedDescription)")
                    }
                    do {
                        let projects = try await api.fetchPagesProjects(accountID: cloudflareAccount.id)
                        for project in projects where matches([project.name, project.subdomain]) {
                            results.append(GlobalSearchResult(
                                kind: "Pages",
                                title: project.displayName,
                                subtitle: project.subdomain ?? cloudflareAccount.name,
                                accountName: account.displayName
                            ))
                        }
                    } catch {
                        errors.append("\(account.displayName) Pages：\(error.localizedDescription)")
                    }
                    do {
                        let buckets = try await api.fetchR2Buckets(accountID: cloudflareAccount.id)
                        for bucket in buckets where matches([bucket.name, bucket.location]) {
                            results.append(GlobalSearchResult(
                                kind: "R2",
                                title: bucket.displayName,
                                subtitle: cloudflareAccount.name,
                                accountName: account.displayName
                            ))
                        }
                    } catch {
                        errors.append("\(account.displayName) R2：\(error.localizedDescription)")
                    }
                    do {
                        let queues = try await api.fetchQueues(accountID: cloudflareAccount.id)
                        for queue in queues where matches([queue.queueName, queue.queueID]) {
                            results.append(GlobalSearchResult(
                                kind: "Queue",
                                title: queue.displayName,
                                subtitle: cloudflareAccount.name,
                                accountName: account.displayName
                            ))
                        }
                    } catch {
                        errors.append("\(account.displayName) Queues：\(error.localizedDescription)")
                    }
                    do {
                        let databases = try await api.fetchD1Databases(accountID: cloudflareAccount.id)
                        for database in databases where matches([database.name, database.uuid]) {
                            results.append(GlobalSearchResult(
                                kind: "D1",
                                title: database.displayName,
                                subtitle: cloudflareAccount.name,
                                accountName: account.displayName
                            ))
                        }
                    } catch {
                        errors.append("\(account.displayName) D1：\(error.localizedDescription)")
                    }
                    do {
                        let namespaces = try await api.fetchKVNamespaces(accountID: cloudflareAccount.id)
                        for namespace in namespaces where matches([namespace.title, namespace.id]) {
                            results.append(GlobalSearchResult(
                                kind: "KV",
                                title: namespace.title,
                                subtitle: cloudflareAccount.name,
                                accountName: account.displayName
                            ))
                        }
                    } catch {
                        errors.append("\(account.displayName) KV：\(error.localizedDescription)")
                    }
                    do {
                        let tunnels = try await api.fetchTunnels(accountID: cloudflareAccount.id)
                        for tunnel in tunnels where matches([tunnel.str("name"), tunnel.str("status"), tunnel.str("id")]) {
                            results.append(GlobalSearchResult(
                                kind: "Tunnel",
                                title: tunnel.str("name") ?? "未命名 Tunnel",
                                subtitle: "\(cloudflareAccount.name) · \(tunnel.str("status") ?? "未知状态")",
                                accountName: account.displayName
                            ))
                        }
                    } catch {
                        errors.append("\(account.displayName) Tunnel：\(error.localizedDescription)")
                    }
                    do {
                        let apps = try await api.fetchAccessApps(accountID: cloudflareAccount.id)
                        for app in apps where matches([app.str("name"), app.str("domain"), app.str("type")]) {
                            results.append(GlobalSearchResult(
                                kind: "Access",
                                title: app.str("name") ?? "未命名应用",
                                subtitle: app.str("domain") ?? cloudflareAccount.name,
                                accountName: account.displayName
                            ))
                        }
                    } catch {
                        errors.append("\(account.displayName) Access：\(error.localizedDescription)")
                    }
                    do {
                        let widgets = try await api.fetchTurnstileWidgets(accountID: cloudflareAccount.id)
                        for widget in widgets {
                            let domains = widget.list("domains").compactMap { $0.stringValue }
                            if matches([widget.str("name"), widget.str("sitekey")] + domains) {
                                results.append(GlobalSearchResult(
                                    kind: "Turnstile",
                                    title: widget.str("name") ?? "未命名站点",
                                    subtitle: domains.joined(separator: ", "),
                                    accountName: account.displayName
                                ))
                            }
                        }
                    } catch {
                        errors.append("\(account.displayName) Turnstile：\(error.localizedDescription)")
                    }
                }
            } catch {
                errors.append("\(account.displayName) Cloudflare 账户：\(error.localizedDescription)")
            }
        }

        RemoteLog.shared.log(
            event: "global_search_completed",
            durationMs: Int(Date().timeIntervalSince(started) * 1000),
            count: results.count,
            detail: "accounts=\(accounts.count) errors=\(errors.count)"
        )
    }
}

struct GlobalSearchView: View {
    let accounts: [CFAccount]
    @StateObject private var vm = GlobalSearchViewModel()
    @State private var query = ""

    var body: some View {
        List {
            Section {
                HStack(spacing: 10) {
                    TextField("搜索域名、DNS、Worker、Tunnel、Access、Turnstile、Email 规则等", text: $query)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .submitLabel(.search)
                        .onSubmit { runSearch() }
                    Button("搜索") { runSearch() }
                        .disabled(vm.isSearching || query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Text("会逐个搜索全部已保存账号；某个账号权限不足时只提示该账号，不影响其他结果。搜索词不会上报远程日志。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                if vm.isSearching {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(vm.progressText.isEmpty ? "正在搜索…" : vm.progressText)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }

            if !vm.errors.isEmpty {
                Section(header: Text("部分搜索失败")) {
                    ForEach(Array(vm.errors.enumerated()), id: \.offset) { _, message in
                        Text(message)
                            .font(.caption)
                            .foregroundColor(.orange)
                    }
                }
            }

            Section(header: Text("结果（\(vm.results.count)）")) {
                if vm.results.isEmpty && vm.hasSearched && !vm.isSearching {
                    Text("没有找到匹配资源")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                ForEach(vm.results) { result in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            StatusPill(text: result.kind, color: CFTheme.orange)
                            Text(result.title)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                        }
                        Text("\(result.accountName) · \(result.subtitle)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .navigationTitle("全局搜索")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .onAppear {
            RemoteLog.shared.log(event: "page_view", detail: "global_search")
        }
    }

    private func runSearch() {
        Task { await vm.search(query: query, accounts: accounts) }
    }
}
