import SwiftUI

/// 「更多」标签页：Workers 生态（Pages / R2 / Queues）与应用设置入口
struct MoreView: View {
    @StateObject private var vm: EcosystemViewModel
    let accounts: [CFAccount]
    let currentAccountID: String
    @Binding var showAccountManager: Bool

    @State private var showAccountPicker = false

    init(
        api: CloudflareAPI,
        accounts: [CFAccount] = [],
        currentAccountID: String = "",
        showAccountManager: Binding<Bool>
    ) {
        _vm = StateObject(wrappedValue: EcosystemViewModel(api: api))
        self.accounts = accounts
        self.currentAccountID = currentAccountID
        _showAccountManager = showAccountManager
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )
    }

    var body: some View {
        NavigationView {
            List {
                if let account = vm.selectedAccount, vm.accounts.count > 1 {
                    Section(header: Text("当前账户")) {
                        Button {
                            showAccountPicker = true
                        } label: {
                            HStack {
                                Image(systemName: "building.2").foregroundColor(.blue)
                                Text(account.name).foregroundColor(.primary).lineLimit(1)
                                Spacer()
                                Image(systemName: "chevron.down")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                        }
                    }
                }

                Section(header: Text("健康")) {
                    NavigationLink(destination: HealthOverviewView(api: vm.api)) {
                        HStack(spacing: 10) {
                            Image(systemName: "heart.text.square.fill").foregroundColor(.green)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("健康总览")
                                Text("域名、HTTPS 探活、证书、Workers 与存储用量")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                        }
                    }
                }

                Section(header: Text("Workers 生态")) {
                    NavigationLink(destination: PagesProjectsView(vm: vm)) {
                        MoreRow(icon: "doc.richtext.fill", color: .blue, title: "Pages 项目", count: vm.pagesProjects.count)
                    }
                    NavigationLink(destination: R2BucketsView(vm: vm, currentAccountID: currentAccountID)) {
                        MoreRow(icon: "externaldrive.fill", color: CFTheme.orange, title: "R2 存储桶", count: vm.r2Buckets.count)
                    }
                    NavigationLink(destination: QueuesView(vm: vm)) {
                        MoreRow(icon: "tray.and.arrow.down.fill", color: .purple, title: "Queues 队列", count: vm.queues.count)
                    }
                    NavigationLink(destination: D1DatabasesView(vm: vm)) {
                        MoreRow(icon: "cylinder.split.1x2.fill", color: .teal, title: "D1 数据库", count: vm.d1Databases.count)
                    }
                }

                Section(header: Text("域名与规则")) {
                    NavigationLink(destination: ZoneFeatureHubView(api: vm.api, title: "域名工具") { zone in AnyView(DomainToolsView(api: vm.api, zone: zone)) }) {
                        MoreRow(icon: "wrench.and.screwdriver.fill", color: .teal, title: "域名工具（DDNS/模板/体检）", count: nil)
                    }
                    NavigationLink(destination: ZoneFeatureHubView(api: vm.api, title: "Email Routing") { zone in AnyView(EmailRoutingView(api: vm.api, zone: zone)) }) {
                        MoreRow(icon: "envelope.fill", color: .blue, title: "Email Routing 邮件转发", count: nil)
                    }
                    NavigationLink(destination: ZoneFeatureHubView(api: vm.api, title: "现代规则") { zone in AnyView(ModernRulesView(api: vm.api, zone: zone)) }) {
                        MoreRow(icon: "shield.lefthalf.filled", color: CFTheme.orange, title: "现代规则（WAF/限流/重定向）", count: nil)
                    }
                    NavigationLink(destination: ZoneFeatureHubView(api: vm.api, title: "Zone 分析") { zone in AnyView(ZoneAnalyticsView(api: vm.api, zone: zone)) }) {
                        MoreRow(icon: "chart.bar.fill", color: .green, title: "Zone 分析", count: nil)
                    }
                }

                Section(header: Text("Zero Trust 与账号")) {
                    NavigationLink(destination: ZeroTrustView(
                        api: vm.api,
                        accountID: vm.selectedAccountID ?? currentAccountID
                    )) {
                        MoreRow(icon: "network", color: .indigo, title: "Tunnel / Zero Trust", count: nil)
                    }
                    NavigationLink(destination: IPListsView(
                        api: vm.api,
                        accountID: vm.selectedAccountID ?? currentAccountID
                    )) {
                        MoreRow(icon: "list.bullet.rectangle.fill", color: .purple, title: "IP 列表", count: nil)
                    }
                    NavigationLink(destination: TurnstileView(
                        api: vm.api,
                        accountID: vm.selectedAccountID ?? currentAccountID
                    )) {
                        MoreRow(icon: "checkmark.shield.fill", color: .green, title: "Turnstile 验证", count: nil)
                    }
                    NavigationLink(destination: AuditLogsView(
                        api: vm.api,
                        accountID: vm.selectedAccountID ?? currentAccountID
                    )) {
                        MoreRow(icon: "doc.text.magnifyingglass", color: .gray, title: "账号审计日志", count: nil)
                    }
                }

                Section(header: Text("工具")) {
                    NavigationLink(destination: GlobalSearchView(accounts: accounts)) {
                        HStack(spacing: 10) {
                            Image(systemName: "magnifyingglass").foregroundColor(CFTheme.orange)
                            Text("全局搜索")
                            Spacer()
                        }
                    }
                    NavigationLink(destination: HistoryView(api: vm.api, currentAccountID: currentAccountID)) {
                        HStack(spacing: 10) {
                            Image(systemName: "clock.arrow.circlepath").foregroundColor(.purple)
                            Text("操作历史与 DNS 快照")
                            Spacer()
                        }
                    }
                }

                Section(header: Text("应用")) {
                    NavigationLink(destination: SettingsView(
                        api: vm.api,
                        accounts: accounts,
                        currentAccountID: currentAccountID
                    )) {
                        HStack(spacing: 10) {
                            Image(systemName: "gearshape.fill").foregroundColor(.gray)
                            Text("设置、安全与远程日志")
                            Spacer()
                        }
                    }
                }

                if vm.isLoading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                }
            }
            .navigationTitle("更多")
            .tint(CFTheme.orange)
            .task { await vm.load() }
            .refreshable { await vm.load() }
            .cfToast(vm.toast)
            .alert("操作失败", isPresented: errorBinding) {
                Button("好", role: .cancel) {}
            } message: {
                Text(vm.errorMessage ?? "")
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { showAccountManager = true } label: {
                        Image(systemName: "person.crop.circle")
                    }
                }
            }
            .sheet(isPresented: $showAccountPicker) {
                EcosystemAccountPickerView(vm: vm)
            }
        }
    }
}

private struct MoreRow: View {
    let icon: String
    let color: Color
    let title: String
    let count: Int?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 32, height: 32)
                .background(color)
                .cornerRadius(8)
            Text(title)
            Spacer()
            if let count = count {
                Text("\(count)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }
}

private struct EcosystemAccountPickerView: View {
    @ObservedObject var vm: EcosystemViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                ForEach(vm.accounts) { account in
                    HStack {
                        Image(systemName: account.id == vm.selectedAccountID ? "checkmark.circle.fill" : "circle")
                            .foregroundColor(account.id == vm.selectedAccountID ? .green : .secondary)
                        Text(account.name)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        Task {
                            await vm.switchAccount(account.id)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle("选择账户")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Pages 项目

struct PagesProjectsView: View {
    @ObservedObject var vm: EcosystemViewModel

    var body: some View {
        List {
            if let err = vm.pagesError {
                Section {
                    Text(err).font(.caption).foregroundColor(.red)
                }
            }
            Section(header: Text("项目（\(vm.pagesProjects.count)）")) {
                if vm.pagesProjects.isEmpty && vm.pagesError == nil {
                    Text("暂无 Pages 项目").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.pagesProjects, id: \.uid) { project in
                    NavigationLink(destination: PagesProjectDetailView(
                        api: vm.api,
                        accountID: vm.selectedAccountID ?? "",
                        projectName: project.name ?? project.uid
                    )) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(project.displayName)
                            .font(.subheadline.weight(.medium))
                        if let sub = project.subdomain, !sub.isEmpty {
                            Text(sub)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                        if let deploy = project.latestDeployment {
                            Text("最近部署：\(deploy.environment ?? "—") \(datePrefix(deploy.createdOn ?? ""))")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                    }
                }
            }
        }
        .navigationTitle("Pages 项目")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .refreshable { await vm.loadEcosystem() }
    }

    private func datePrefix(_ raw: String) -> String {
        raw.isEmpty ? "" : String(raw.prefix(10))
    }
}

// MARK: - R2 存储桶

struct R2BucketsView: View {
    @ObservedObject var vm: EcosystemViewModel
    var currentAccountID: String = ""
    @State private var showCreate = false

    var body: some View {
        List {
            if let err = vm.r2Error {
                Section {
                    Text(err).font(.caption).foregroundColor(.red)
                }
            }
            Section(header: Text("存储桶（\(vm.r2Buckets.count)）")) {
                if vm.r2Buckets.isEmpty && vm.r2Error == nil {
                    Text("暂无 R2 存储桶").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.r2Buckets, id: \.uid) { bucket in
                    NavigationLink(destination: R2BucketDetailView(
                        api: vm.api,
                        accountID: vm.selectedAccountID ?? "",
                        bucketName: bucket.displayName,
                        currentAccountID: currentAccountID
                    )) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(bucket.displayName)
                            .font(.subheadline.weight(.medium))
                        HStack(spacing: 8) {
                            if let location = bucket.location, !location.isEmpty {
                                Text("区域 \(location)")
                            }
                            if let cls = bucket.storageClass, !cls.isEmpty {
                                Text(cls)
                            }
                            if let created = bucket.creationDate, !created.isEmpty {
                                Text(String(created.prefix(10)))
                            }
                        }
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 2)
                    }
                }
                Button {
                    showCreate = true
                } label: {
                    Label("新建存储桶", systemImage: "plus")
                }
            }
        }
        .navigationTitle("R2 存储桶")
        .sheet(isPresented: $showCreate) {
            R2BucketCreateView { name, location, storageClass in
                Task {
                    await vm.createR2Bucket(
                        name: name,
                        locationHint: location,
                        storageClass: storageClass
                    )
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .refreshable { await vm.loadEcosystem() }
    }
}

// MARK: - Queues 队列

struct QueuesView: View {
    @ObservedObject var vm: EcosystemViewModel
    @State private var showCreate = false

    var body: some View {
        List {
            if let err = vm.queuesError {
                Section {
                    Text(err).font(.caption).foregroundColor(.red)
                }
            }
            Section(header: Text("队列（\(vm.queues.count)）")) {
                if vm.queues.isEmpty && vm.queuesError == nil {
                    Text("暂无队列").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.queues, id: \.uid) { queue in
                    NavigationLink(destination: QueueDetailView(
                        api: vm.api,
                        accountID: vm.selectedAccountID ?? "",
                        queueID: queue.queueID ?? queue.uid,
                        queueName: queue.displayName
                    )) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(queue.displayName)
                            .font(.subheadline.weight(.medium))
                        if let qid = queue.queueID, qid != queue.queueName {
                            Text(qid)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.vertical, 2)
                    }
                }
                Button {
                    showCreate = true
                } label: {
                    Label("新建队列", systemImage: "plus")
                }
            }
        }
        .navigationTitle("Queues 队列")
        .sheet(isPresented: $showCreate) {
            SimpleNameCreateView(
                title: "新建队列",
                placeholder: "队列名（小写字母、数字、连字符）",
                note: "创建后可在详情里添加 Worker 消费者。"
            ) { name in
                Task { await vm.createQueue(name: name) }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .refreshable { await vm.loadEcosystem() }
    }
}


// MARK: - D1 数据库

struct D1DatabasesView: View {
    @ObservedObject var vm: EcosystemViewModel
    @State private var showCreate = false

    var body: some View {
        List {
            if let err = vm.d1Error {
                Section {
                    Text(err).font(.caption).foregroundColor(.red)
                }
            }
            Section(header: Text("数据库（\(vm.d1Databases.count)）")) {
                if vm.d1Databases.isEmpty && vm.d1Error == nil {
                    Text("暂无 D1 数据库").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.d1Databases) { database in
                    NavigationLink(destination: D1DatabaseDetailView(
                        api: vm.api,
                        accountID: vm.selectedAccountID ?? "",
                        databaseID: database.id,
                        databaseName: database.displayName
                    )) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(database.displayName)
                                .font(.subheadline.weight(.medium))
                            HStack(spacing: 8) {
                                if let size = database.fileSize {
                                    Text(R2BucketDetailView.byteText(size))
                                }
                                if let created = database.createdAt {
                                    Text(String(created.prefix(10)))
                                }
                                if let version = database.version {
                                    Text(version)
                                }
                            }
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                }
                Button {
                    showCreate = true
                } label: {
                    Label("新建数据库", systemImage: "plus")
                }
            }
        }
        .navigationTitle("D1 数据库")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .refreshable { await vm.loadEcosystem() }
        .sheet(isPresented: $showCreate) {
            D1CreateView { name, location in
                Task {
                    await vm.createD1Database(name: name, locationHint: location)
                }
            }
        }
    }
}

private struct SimpleNameCreateView: View {
    let title: String
    let placeholder: String
    let note: String
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        NavigationView {
            Form {
                Section {
                    TextField(placeholder, text: $name)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }
                Section {
                    Text(note).font(.caption).foregroundColor(.secondary)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("创建") {
                        onSave(name.trimmingCharacters(in: .whitespaces))
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

private struct R2BucketCreateView: View {
    let onSave: (String, String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var location = ""
    @State private var storageClass = ""

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("存储桶")) {
                    TextField("桶名（小写字母、数字、连字符）", text: $name)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                    Picker("区域提示", selection: $location) {
                        Text("自动").tag("")
                        Text("西欧 WEUR").tag("weur")
                        Text("东欧 EEUR").tag("eeur")
                        Text("亚太 APAC").tag("apac")
                        Text("北美西部 WNAM").tag("wnam")
                        Text("北美东部 ENAM").tag("enam")
                        Text("大洋洲 OC").tag("oc")
                    }
                    Picker("存储类别", selection: $storageClass) {
                        Text("标准").tag("")
                        Text("低频访问").tag("InfrequentAccess")
                    }
                }
            }
            .navigationTitle("新建存储桶")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("创建") {
                        onSave(
                            name.trimmingCharacters(in: .whitespaces),
                            location,
                            storageClass
                        )
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

private struct D1CreateView: View {
    let onSave: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var location = ""

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("数据库")) {
                    TextField("数据库名", text: $name)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                    Picker("位置提示", selection: $location) {
                        Text("自动").tag("")
                        Text("亚太 APAC").tag("apac")
                        Text("西欧 WEUR").tag("weur")
                        Text("东欧 EEUR").tag("eeur")
                        Text("北美西部 WNAM").tag("wnam")
                        Text("北美东部 ENAM").tag("enam")
                        Text("大洋洲 OC").tag("oc")
                    }
                }
            }
            .navigationTitle("新建 D1 数据库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("创建") {
                        onSave(name.trimmingCharacters(in: .whitespaces), location)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
