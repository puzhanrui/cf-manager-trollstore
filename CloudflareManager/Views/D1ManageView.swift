import SwiftUI
import CryptoKit

struct D1TableInfo: Identifiable {
    let name: String
    let sql: String?
    var columns: [D1ColumnInfo] = []
    var id: String { name }
}

struct D1ColumnInfo: Identifiable {
    let name: String
    let type: String
    let notNull: Bool
    let primaryKey: Bool
    var id: String { name }
}

struct D1QueryOutcome {
    var columns: [String] = []
    var rows: [[String]] = []
    var summary: String = ""
}

@MainActor
final class D1DatabaseViewModel: ObservableObject {
    @Published var database: CFD1Database?
    @Published var tables: [D1TableInfo] = []
    @Published var tablesError: String?
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var toast: String?
    @Published var outcome: D1QueryOutcome?
    @Published var isRunningQuery = false
    @Published var queryHistory: [String] = []
    @Published var importStatus: String?

    let api: CloudflareAPI
    let accountID: String
    let databaseID: String
    let databaseName: String

    init(api: CloudflareAPI, accountID: String, databaseID: String, databaseName: String) {
        self.api = api
        self.accountID = accountID
        self.databaseID = databaseID
        self.databaseName = databaseName
        queryHistory = UserDefaults.standard.stringArray(
            forKey: historyKey
        ) ?? []
    }

    private var historyKey: String { "cf_d1_query_history_\(databaseID)" }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            database = try await api.fetchD1Database(
                accountID: accountID,
                databaseID: databaseID
            )
        } catch {
            errorMessage = error.localizedDescription
        }
        await loadTables()
    }

    func loadTables() async {
        do {
            let results = try await api.queryD1(
                accountID: accountID,
                databaseID: databaseID,
                sql: "SELECT name, sql FROM sqlite_schema WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name"
            )
            var loaded: [D1TableInfo] = []
            for row in results.first?.results ?? [] {
                guard let name = row["name"]?.stringValue else { continue }
                var table = D1TableInfo(name: name, sql: row["sql"]?.stringValue)
                table.columns = await loadColumns(tableName: name)
                loaded.append(table)
            }
            tables = loaded
            tablesError = nil
        } catch {
            tables = []
            tablesError = error.localizedDescription
        }
    }

    private func loadColumns(tableName: String) async -> [D1ColumnInfo] {
        let escaped = tableName.replacingOccurrences(of: "\"", with: "\"\"")
        guard let results = try? await api.queryD1(
            accountID: accountID,
            databaseID: databaseID,
            sql: "PRAGMA table_info(\"\(escaped)\")"
        ) else {
            return []
        }
        return (results.first?.results ?? []).compactMap { row in
            guard let name = row["name"]?.stringValue else { return nil }
            return D1ColumnInfo(
                name: name,
                type: row["type"]?.stringValue ?? "",
                notNull: (row["notnull"]?.numberValue ?? 0) != 0,
                primaryKey: (row["pk"]?.numberValue ?? 0) != 0
            )
        }
    }

    static func isDangerousSQL(_ sql: String) -> Bool {
        let upper = sql.uppercased()
        if upper.contains("DROP ") || upper.contains("TRUNCATE")
            || upper.contains("ALTER ") {
            return true
        }
        if upper.contains("DELETE") && !upper.contains("WHERE") {
            return true
        }
        if upper.contains("UPDATE") && !upper.contains("WHERE") {
            return true
        }
        return false
    }

    func runQuery(sql: String, paramsText: String) async {
        let trimmed = sql.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isRunningQuery else { return }
        let params = paramsText
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { String($0) }
        isRunningQuery = true
        defer { isRunningQuery = false }
        let started = Date()
        do {
            let results = try await api.queryD1(
                accountID: accountID,
                databaseID: databaseID,
                sql: trimmed,
                params: params
            )
            outcome = Self.makeOutcome(results: results)
            saveHistory(trimmed)
            RemoteLog.shared.log(
                event: "d1_query_succeeded",
                durationMs: Int(Date().timeIntervalSince(started) * 1000),
                count: results.count
            )
            await loadTables()
            if let refreshed = try? await api.fetchD1Database(
                accountID: accountID,
                databaseID: databaseID
            ) {
                database = refreshed
            }
        } catch {
            errorMessage = error.localizedDescription
            RemoteLog.shared.log(
                event: "d1_query_failed",
                level: "error",
                durationMs: Int(Date().timeIntervalSince(started) * 1000)
            )
        }
    }

    private static func makeOutcome(results: [CFD1QueryResult]) -> D1QueryOutcome {
        var outcome = D1QueryOutcome()
        var summaries: [String] = []
        for (index, result) in results.enumerated() {
            let rows = result.results ?? []
            if index == 0 {
                var columns: [String] = []
                for row in rows {
                    for key in row.keys.sorted() where !columns.contains(key) {
                        columns.append(key)
                    }
                }
                outcome.columns = columns
                outcome.rows = rows.map { row in
                    columns.map { row[$0]?.displayText ?? "NULL" }
                }
            }
            var parts = ["语句 \(index + 1)：\(rows.count) 行"]
            if let meta = result.meta {
                if let duration = meta.duration {
                    parts.append(String(format: "%.1f ms", duration))
                }
                if let read = meta.rowsRead { parts.append("读 \(read)") }
                if let written = meta.rowsWritten { parts.append("写 \(written)") }
                if let changes = meta.changes, changes > 0 {
                    parts.append("变更 \(changes)")
                }
            }
            summaries.append(parts.joined(separator: " · "))
        }
        if results.count > 1 {
            summaries.append("表格只显示第一条语句结果")
        }
        outcome.summary = summaries.joined(separator: "\n")
        return outcome
    }

    private func saveHistory(_ sql: String) {
        var history = queryHistory.filter { $0 != sql }
        history.insert(sql, at: 0)
        queryHistory = Array(history.prefix(30))
        UserDefaults.standard.set(queryHistory, forKey: historyKey)
    }

    func clearHistory() {
        queryHistory = []
        UserDefaults.standard.removeObject(forKey: historyKey)
    }

    func deleteDatabase() async -> Bool {
        let started = Date()
        do {
            try await api.deleteD1Database(
                accountID: accountID,
                databaseID: databaseID
            )
            api.recordHistory(
                kind: "d1_database_delete",
                title: "删除 D1 数据库",
                detail: "数据库 \(databaseName)",
                reversible: false
            )
            RemoteLog.shared.log(
                event: "d1_operation_succeeded",
                durationMs: Int(Date().timeIntervalSince(started) * 1000),
                detail: "d1_database_delete"
            )
            return true
        } catch {
            errorMessage = error.localizedDescription
            RemoteLog.shared.log(
                event: "d1_operation_failed",
                level: "error",
                durationMs: Int(Date().timeIntervalSince(started) * 1000),
                detail: "d1_database_delete"
            )
            return false
        }
    }

    func importSQL(fileURL: URL) async {
        let needsAccess = fileURL.startAccessingSecurityScopedResource()
        defer {
            if needsAccess { fileURL.stopAccessingSecurityScopedResource() }
        }
        let started = Date()
        importStatus = "正在读取 SQL 文件…"
        do {
            let data = try Data(contentsOf: fileURL)
            if data.count > 100 * 1024 * 1024 {
                importStatus = nil
                errorMessage = "SQL 文件超过 100 MB，手机端导入不建议这么大，请用电脑 wrangler 导入。"
                return
            }
            let etag = Insecure.MD5.hash(data: data)
                .map { String(format: "%02x", $0) }
                .joined()
            importStatus = "正在初始化导入…"
            let initResult = try await api.d1Import(
                accountID: accountID,
                databaseID: databaseID,
                draft: CFD1ImportRequest(action: "init", etag: etag)
            )
            guard let uploadURLText = initResult.uploadURL,
                  let uploadURL = URL(string: uploadURLText),
                  let filename = initResult.filename else {
                throw CFServiceError.decode("导入初始化未返回上传地址")
            }
            importStatus = "正在上传 SQL 文件…"
            var uploadRequest = URLRequest(url: uploadURL)
            uploadRequest.httpMethod = "PUT"
            uploadRequest.httpBody = data
            let (_, uploadResponse) = try await URLSession.shared.data(
                for: uploadRequest
            )
            guard let http = uploadResponse as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else {
                throw CFServiceError.http(
                    status: (uploadResponse as? HTTPURLResponse)?.statusCode ?? 0,
                    message: "SQL 文件上传失败"
                )
            }
            importStatus = "正在执行导入（期间数据库会被阻塞）…"
            var result = try await api.d1Import(
                accountID: accountID,
                databaseID: databaseID,
                draft: CFD1ImportRequest(
                    action: "ingest",
                    etag: etag,
                    filename: filename
                )
            )
            var attempts = 0
            while result.status != "complete" && attempts < 120 {
                if result.status == "error" || result.error != nil {
                    if result.error == "Not currently importing anything." {
                        break
                    }
                    throw CFServiceError.cloudflare([
                        result.error ?? "导入失败"
                    ])
                }
                try await Task.sleep(nanoseconds: 1_000_000_000)
                result = try await api.d1Import(
                    accountID: accountID,
                    databaseID: databaseID,
                    draft: CFD1ImportRequest(
                        action: "poll",
                        currentBookmark: result.atBookmark
                    )
                )
                attempts += 1
                importStatus = "导入进行中…（\(attempts)）"
            }
            importStatus = nil
            api.recordHistory(
                kind: "d1_import",
                title: "导入 D1 SQL 文件",
                detail: "数据库 \(databaseName) 导入完成",
                reversible: false
            )
            RemoteLog.shared.log(
                event: "d1_import_succeeded",
                durationMs: Int(Date().timeIntervalSince(started) * 1000)
            )
            showToast("导入完成")
            await load()
        } catch {
            importStatus = nil
            errorMessage = "导入失败：\(error.localizedDescription)"
            RemoteLog.shared.log(
                event: "d1_import_failed",
                level: "error",
                durationMs: Int(Date().timeIntervalSince(started) * 1000)
            )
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

struct D1DatabaseDetailView: View {
    @StateObject private var vm: D1DatabaseViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var sqlText = ""
    @State private var paramsText = ""
    @State private var showDangerConfirm = false
    @State private var showDeleteDatabase = false
    @State private var deleteConfirmText = ""
    @State private var showImporter = false

    init(api: CloudflareAPI, accountID: String, databaseID: String, databaseName: String) {
        _vm = StateObject(wrappedValue: D1DatabaseViewModel(
            api: api,
            accountID: accountID,
            databaseID: databaseID,
            databaseName: databaseName
        ))
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )
    }

    var body: some View {
        List {
            Section(header: Text("数据库")) {
                infoRow("名称", vm.databaseName)
                infoRow("ID", vm.databaseID)
                if let database = vm.database {
                    if let size = database.fileSize {
                        infoRow("大小", R2BucketDetailView.byteText(size))
                    }
                    infoRow("表数量", "\(vm.tables.count)（实时查询）")
                    if let version = database.version {
                        infoRow("版本", version)
                    }
                    if let region = database.runningInRegion {
                        infoRow("运行区域", region)
                    }
                    if let created = database.createdAt {
                        infoRow("创建时间", String(created.prefix(10)))
                    }
                }
                Button {
                    showImporter = true
                } label: {
                    Label("导入 SQL 文件", systemImage: "square.and.arrow.down")
                }
                if let status = vm.importStatus {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text(status).font(.caption)
                    }
                }
            }

            Section(header: Text("表（\(vm.tables.count)）")) {
                if let error = vm.tablesError {
                    Text(error).font(.caption).foregroundColor(.orange)
                } else if vm.tables.isEmpty && !vm.isLoading {
                    Text("暂无表").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.tables) { table in
                    DisclosureGroup {
                        ForEach(table.columns) { column in
                            HStack {
                                Text(column.name)
                                    .font(.system(size: 12, design: .monospaced))
                                Spacer()
                                Text(column.type)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                if column.primaryKey {
                                    StatusPill(text: "主键", color: .orange)
                                }
                                if column.notNull {
                                    StatusPill(text: "非空", color: .blue)
                                }
                            }
                        }
                        if let sql = table.sql {
                            Text(sql)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.secondary)
                                .textSelection(.enabled)
                        }
                        Button("查询此表前 100 行") {
                            sqlText = "SELECT * FROM \"\(table.name)\" LIMIT 100;"
                        }
                        .font(.caption)
                    } label: {
                        HStack {
                            Image(systemName: "tablecells")
                                .foregroundColor(.teal)
                            Text(table.name)
                            Spacer()
                            Text("\(table.columns.count) 列")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }

            Section(header: Text("SQL 控制台")) {
                TextEditor(text: $sqlText)
                    .font(.system(size: 13, design: .monospaced))
                    .frame(minHeight: 110)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.secondary.opacity(0.3))
                    )
                TextField("参数（每行一个，对应 ? 占位符，可留空）", text: $paramsText)
                    .font(.system(size: 12, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                Text("支持分号拼接多条语句；参数按字符串传。DROP/TRUNCATE/ALTER 或无 WHERE 的 DELETE/UPDATE 会先二次确认。SQL 内容不进远程日志。")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Button {
                    if D1DatabaseViewModel.isDangerousSQL(sqlText) {
                        showDangerConfirm = true
                    } else {
                        Task { await vm.runQuery(sql: sqlText, paramsText: paramsText) }
                    }
                } label: {
                    HStack {
                        Spacer()
                        if vm.isRunningQuery {
                            ProgressView()
                        } else {
                            Label("执行 SQL", systemImage: "play.fill")
                        }
                        Spacer()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(CFTheme.orange)
                .disabled(
                    vm.isRunningQuery
                        || sqlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )
            }

            if let outcome = vm.outcome {
                Section(header: Text("结果")) {
                    Text(outcome.summary)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    if outcome.columns.isEmpty {
                        Text("无返回行").font(.caption).foregroundColor(.secondary)
                    } else {
                        ScrollView(.horizontal, showsIndicators: true) {
                            VStack(alignment: .leading, spacing: 0) {
                                HStack(spacing: 0) {
                                    ForEach(outcome.columns, id: \.self) { column in
                                        Text(column)
                                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                            .frame(width: 130, alignment: .leading)
                                            .padding(.vertical, 4)
                                    }
                                }
                                Divider()
                                ForEach(Array(outcome.rows.enumerated()), id: \.offset) { _, row in
                                    HStack(spacing: 0) {
                                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                                            Text(cell)
                                                .font(.system(size: 11, design: .monospaced))
                                                .frame(width: 130, alignment: .leading)
                                                .lineLimit(3)
                                                .padding(.vertical, 3)
                                                .textSelection(.enabled)
                                        }
                                    }
                                    Divider()
                                }
                            }
                        }
                    }
                }
            }

            if !vm.queryHistory.isEmpty {
                Section(header: Text("查询历史（本机）")) {
                    ForEach(vm.queryHistory, id: \.self) { history in
                        Button {
                            sqlText = history
                        } label: {
                            Text(history)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.primary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    Button("清空查询历史", role: .destructive) {
                        vm.clearHistory()
                    }
                }
            }

            Section {
                Button(role: .destructive) {
                    deleteConfirmText = ""
                    showDeleteDatabase = true
                } label: {
                    HStack {
                        Spacer()
                        Label("删除此数据库", systemImage: "trash")
                        Spacer()
                    }
                }
            }

            if vm.isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .navigationTitle(vm.databaseName)
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .task { await vm.load() }
        .refreshable { await vm.load() }
        .cfToast(vm.toast)
        .alert("操作失败", isPresented: errorBinding) {
            Button("好", role: .cancel) {}
        } message: {
            Text(vm.errorMessage ?? "")
        }
        .confirmationDialog(
            "危险 SQL 确认",
            isPresented: $showDangerConfirm,
            titleVisibility: .visible
        ) {
            Button("确认执行", role: .destructive) {
                Task { await vm.runQuery(sql: sqlText, paramsText: paramsText) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("这条 SQL 包含 DROP/TRUNCATE/ALTER，或无 WHERE 的 DELETE/UPDATE，可能删除大量数据且不可撤销。")
        }
        .alert("删除数据库", isPresented: $showDeleteDatabase) {
            TextField("输入数据库名确认", text: $deleteConfirmText)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                Task {
                    if await vm.deleteDatabase() {
                        dismiss()
                    }
                }
            }
            .disabled(deleteConfirmText != vm.databaseName)
        } message: {
            Text("将永久删除数据库「\(vm.databaseName)」及全部数据。请输入数据库名确认。")
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    Task { await vm.importSQL(fileURL: url) }
                }
            case .failure(let error):
                vm.errorMessage = error.localizedDescription
            }
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title).foregroundColor(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing).lineLimit(3)
        }
        .font(.caption)
    }
}
