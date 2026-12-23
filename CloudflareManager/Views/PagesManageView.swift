import SwiftUI

@MainActor
final class PagesProjectViewModel: ObservableObject {
    @Published var project: CFPagesProjectDetail?
    @Published var deployments: [CFPagesDeploymentFull] = []
    @Published var domains: [CFPagesDomain] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var sectionErrors: [String: String] = [:]
    @Published var toast: String?

    let api: CloudflareAPI
    let accountID: String
    let projectName: String

    init(api: CloudflareAPI, accountID: String, projectName: String) {
        self.api = api
        self.accountID = accountID
        self.projectName = projectName
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        sectionErrors = [:]
        do {
            project = try await api.fetchPagesProject(
                accountID: accountID,
                projectName: projectName
            )
        } catch {
            errorMessage = error.localizedDescription
        }
        do {
            deployments = try await api.fetchPagesDeployments(
                accountID: accountID,
                projectName: projectName
            )
        } catch {
            sectionErrors["deployments"] = error.localizedDescription
        }
        do {
            domains = try await api.fetchPagesDomains(
                accountID: accountID,
                projectName: projectName
            )
        } catch {
            sectionErrors["domains"] = error.localizedDescription
        }
    }

    func retry(_ deployment: CFPagesDeploymentFull) async {
        guard let id = deployment.id else { return }
        await perform(
            kind: "pages_retry",
            title: "重试 Pages 部署",
            detail: "\(projectName) 部署 \(deployment.shortID ?? id)"
        ) {
            _ = try await self.api.retryPagesDeployment(
                accountID: self.accountID,
                projectName: self.projectName,
                deploymentID: id
            )
        }
    }

    func rollback(_ deployment: CFPagesDeploymentFull) async {
        guard let id = deployment.id else { return }
        await perform(
            kind: "pages_rollback",
            title: "回滚 Pages 生产部署",
            detail: "\(projectName) 回滚到部署 \(deployment.shortID ?? id)"
        ) {
            _ = try await self.api.rollbackPagesDeployment(
                accountID: self.accountID,
                projectName: self.projectName,
                deploymentID: id
            )
        }
    }

    func addDomain(_ domain: String) async {
        await perform(
            kind: "pages_domain_add",
            title: "添加 Pages 自定义域名",
            detail: "\(projectName) 添加 \(domain)"
        ) {
            _ = try await self.api.addPagesDomain(
                accountID: self.accountID,
                projectName: self.projectName,
                domain: domain
            )
        }
    }

    func deleteDomain(_ domain: CFPagesDomain) async {
        await perform(
            kind: "pages_domain_delete",
            title: "删除 Pages 自定义域名",
            detail: "\(projectName) 删除 \(domain.displayName)"
        ) {
            try await self.api.deletePagesDomain(
                accountID: self.accountID,
                projectName: self.projectName,
                domain: domain.displayName
            )
        }
    }

    func saveEnvVar(
        environment: String,
        name: String,
        value: String,
        isSecret: Bool
    ) async {
        var patch = CFPagesProjectPatch()
        let configPatch = CFPagesEnvConfigPatch(envVars: [
            name: CFPagesEnvVarPatch(
                type: isSecret ? "secret_text" : "plain_text",
                value: value
            )
        ])
        var configs = CFPagesDeploymentConfigsPatch()
        if environment == "production" {
            configs.production = configPatch
        } else {
            configs.preview = configPatch
        }
        patch.deploymentConfigs = configs
        await perform(
            kind: "pages_env_save",
            title: "保存 Pages 环境变量",
            detail: "\(projectName) \(environment) 变量 \(name)（值未记录）"
        ) {
            self.project = try await self.api.patchPagesProject(
                accountID: self.accountID,
                projectName: self.projectName,
                patch: patch
            )
        }
    }

    func deleteEnvVar(environment: String, name: String) async {
        var patch = CFPagesProjectPatch()
        let configPatch = CFPagesEnvConfigPatch(envVars: [name: .delete])
        var configs = CFPagesDeploymentConfigsPatch()
        if environment == "production" {
            configs.production = configPatch
        } else {
            configs.preview = configPatch
        }
        patch.deploymentConfigs = configs
        await perform(
            kind: "pages_env_delete",
            title: "删除 Pages 环境变量",
            detail: "\(projectName) \(environment) 变量 \(name)"
        ) {
            self.project = try await self.api.patchPagesProject(
                accountID: self.accountID,
                projectName: self.projectName,
                patch: patch
            )
        }
    }

    func saveSettings(
        productionBranch: String,
        buildCommand: String,
        destinationDir: String,
        rootDir: String
    ) async {
        var patch = CFPagesProjectPatch()
        let branch = productionBranch.trimmingCharacters(in: .whitespaces)
        patch.productionBranch = branch.isEmpty ? nil : branch
        patch.buildConfig = CFPagesBuildConfigPatch(
            buildCommand: buildCommand,
            destinationDir: destinationDir,
            rootDir: rootDir
        )
        await perform(
            kind: "pages_settings_save",
            title: "保存 Pages 项目设置",
            detail: "\(projectName) 生产分支与构建配置"
        ) {
            self.project = try await self.api.patchPagesProject(
                accountID: self.accountID,
                projectName: self.projectName,
                patch: patch
            )
        }
    }

    private func perform(
        kind: String,
        title: String,
        detail: String,
        operation: () async throws -> Void
    ) async {
        let started = Date()
        do {
            try await operation()
            api.recordHistory(
                kind: kind,
                title: title,
                detail: detail,
                reversible: false
            )
            RemoteLog.shared.log(
                event: "pages_operation_succeeded",
                durationMs: Int(Date().timeIntervalSince(started) * 1000),
                detail: kind
            )
            showToast("已完成")
            await load()
        } catch {
            errorMessage = error.localizedDescription
            RemoteLog.shared.log(
                event: "pages_operation_failed",
                level: "error",
                durationMs: Int(Date().timeIntervalSince(started) * 1000),
                detail: kind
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

struct PagesProjectDetailView: View {
    @StateObject private var vm: PagesProjectViewModel
    @State private var showAddDomain = false
    @State private var newDomain = ""
    @State private var pendingRollback: CFPagesDeploymentFull?
    @State private var pendingRetry: CFPagesDeploymentFull?
    @State private var pendingDeleteDomain: CFPagesDomain?
    @State private var envEditor: PagesEnvEditorState?
    @State private var pendingDeleteEnv: (environment: String, name: String)?
    @State private var showSettingsEditor = false

    init(api: CloudflareAPI, accountID: String, projectName: String) {
        _vm = StateObject(wrappedValue: PagesProjectViewModel(
            api: api,
            accountID: accountID,
            projectName: projectName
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
            if let project = vm.project {
                Section(header: Text("项目")) {
                    infoRow("名称", project.displayName)
                    if let subdomain = project.subdomain {
                        infoRow("默认域名", subdomain)
                    }
                    if let branch = project.productionBranch
                        ?? project.source?.config?.productionBranch {
                        infoRow("生产分支", branch)
                    }
                    if let source = project.source {
                        let repo = [source.config?.owner, source.config?.repoName]
                            .compactMap { $0 }
                            .joined(separator: "/")
                        infoRow("来源", repo.isEmpty ? (source.type ?? "—") : repo)
                    }
                    if let build = project.buildConfig {
                        infoRow("构建命令", build.buildCommand ?? "—")
                        infoRow("输出目录", build.destinationDir ?? "—")
                        infoRow("根目录", build.rootDir ?? "—")
                    }
                    Button("编辑生产分支与构建配置") { showSettingsEditor = true }
                }
            }

            deploymentsSection
            domainsSection
            envSection(environment: "production", title: "Production 环境变量")
            envSection(environment: "preview", title: "Preview 环境变量")

            if vm.isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .navigationTitle(vm.projectName)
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
        .alert("添加自定义域名", isPresented: $showAddDomain) {
            TextField("example.com", text: $newDomain)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
            Button("取消", role: .cancel) {}
            Button("添加") {
                let domain = newDomain.trimmingCharacters(in: .whitespaces)
                newDomain = ""
                if !domain.isEmpty {
                    Task { await vm.addDomain(domain) }
                }
            }
        } message: {
            Text("域名需要在 Cloudflare 中完成 DNS 与证书验证；添加后请按状态提示处理。")
        }
        .confirmationDialog(
            "回滚生产部署？",
            isPresented: Binding(
                get: { pendingRollback != nil },
                set: { if !$0 { pendingRollback = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("回滚到此部署", role: .destructive) {
                if let deployment = pendingRollback {
                    Task { await vm.rollback(deployment) }
                }
                pendingRollback = nil
            }
            Button("取消", role: .cancel) { pendingRollback = nil }
        } message: {
            Text("生产域名将切回所选的成功部署，当前生产部署会被替换。")
        }
        .confirmationDialog(
            "重试此部署？",
            isPresented: Binding(
                get: { pendingRetry != nil },
                set: { if !$0 { pendingRetry = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("重试部署") {
                if let deployment = pendingRetry {
                    Task { await vm.retry(deployment) }
                }
                pendingRetry = nil
            }
            Button("取消", role: .cancel) { pendingRetry = nil }
        } message: {
            Text("将按原部署配置重新构建并部署。")
        }
        .confirmationDialog(
            "删除自定义域名？",
            isPresented: Binding(
                get: { pendingDeleteDomain != nil },
                set: { if !$0 { pendingDeleteDomain = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let domain = pendingDeleteDomain {
                    Task { await vm.deleteDomain(domain) }
                }
                pendingDeleteDomain = nil
            }
            Button("取消", role: .cancel) { pendingDeleteDomain = nil }
        } message: {
            Text("删除后该域名将不再指向此 Pages 项目。")
        }
        .confirmationDialog(
            "删除环境变量？",
            isPresented: Binding(
                get: { pendingDeleteEnv != nil },
                set: { if !$0 { pendingDeleteEnv = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let target = pendingDeleteEnv {
                    Task {
                        await vm.deleteEnvVar(
                            environment: target.environment,
                            name: target.name
                        )
                    }
                }
                pendingDeleteEnv = nil
            }
            Button("取消", role: .cancel) { pendingDeleteEnv = nil }
        } message: {
            Text("删除后下一次部署起该变量不再可用，此操作不可撤销。")
        }
        .sheet(item: $envEditor) { state in
            PagesEnvEditorView(state: state) { name, value, isSecret in
                Task {
                    await vm.saveEnvVar(
                        environment: state.environment,
                        name: name,
                        value: value,
                        isSecret: isSecret
                    )
                }
            }
        }
        .sheet(isPresented: $showSettingsEditor) {
            if let project = vm.project {
                PagesSettingsEditorView(project: project) {
                    branch, command, destination, root in
                    Task {
                        await vm.saveSettings(
                            productionBranch: branch,
                            buildCommand: command,
                            destinationDir: destination,
                            rootDir: root
                        )
                    }
                }
            }
        }
    }

    private var deploymentsSection: some View {
        Section(header: Text("部署（\(vm.deployments.count)）")) {
            if let error = vm.sectionErrors["deployments"] {
                Text(error).font(.caption).foregroundColor(.red)
            } else if vm.deployments.isEmpty && !vm.isLoading {
                Text("暂无部署").font(.caption).foregroundColor(.secondary)
            }
            ForEach(vm.deployments, id: \.uid) { deployment in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        StatusPill(
                            text: deployment.statusText,
                            color: deployment.isSuccess
                                ? .green
                                : (deployment.isFailed ? .red : .orange)
                        )
                        Text(deployment.environment ?? "—")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Text(String((deployment.createdOn ?? "").prefix(16))
                            .replacingOccurrences(of: "T", with: " "))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    HStack(spacing: 8) {
                        if let branch = deployment.branchText {
                            Text(branch)
                        }
                        if let commit = deployment.commitText {
                            Text(commit)
                        }
                        if let url = deployment.url {
                            Text(url).lineLimit(1)
                        }
                    }
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    HStack(spacing: 12) {
                        Button("重试") { pendingRetry = deployment }
                            .font(.caption)
                        if deployment.environment == "production" && deployment.isSuccess {
                            Button("回滚到此部署") { pendingRollback = deployment }
                                .font(.caption)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var domainsSection: some View {
        Section(header: Text("自定义域名（\(vm.domains.count)）")) {
            if let error = vm.sectionErrors["domains"] {
                Text(error).font(.caption).foregroundColor(.red)
            } else if vm.domains.isEmpty && !vm.isLoading {
                Text("暂无自定义域名").font(.caption).foregroundColor(.secondary)
            }
            ForEach(vm.domains, id: \.uid) { domain in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(domain.displayName).font(.subheadline)
                        Text("状态 \(domain.status ?? "—") · 验证 \(domain.validationData?.status ?? "—") · 证书 \(domain.verificationData?.status ?? "—")")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        if let message = domain.verificationData?.errorMessage,
                           !message.isEmpty {
                            Text(message).font(.caption2).foregroundColor(.orange)
                        }
                    }
                    Spacer()
                    Button(role: .destructive) {
                        pendingDeleteDomain = domain
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.plain)
                }
            }
            Button {
                showAddDomain = true
            } label: {
                Label("添加自定义域名", systemImage: "plus")
            }
        }
    }

    private func envSection(environment: String, title: String) -> some View {
        let config = environment == "production"
            ? vm.project?.deploymentConfigs?.production
            : vm.project?.deploymentConfigs?.preview
        let vars = (config?.envVars ?? [:]).sorted { $0.key < $1.key }
        return Section(header: Text("\(title)（\(vars.count)）")) {
            if vars.isEmpty {
                Text("暂无变量").font(.caption).foregroundColor(.secondary)
            }
            ForEach(vars, id: \.key) { name, variable in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(name).font(.subheadline.weight(.medium))
                            if variable.isSecret {
                                StatusPill(text: "Secret", color: .purple)
                            }
                        }
                        Text(variable.isSecret ? "值不回显" : (variable.value ?? "—"))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("编辑") {
                        envEditor = PagesEnvEditorState(
                            environment: environment,
                            name: name,
                            value: variable.isSecret ? "" : (variable.value ?? ""),
                            isSecret: variable.isSecret
                        )
                    }
                    .font(.caption)
                    Button(role: .destructive) {
                        pendingDeleteEnv = (environment, name)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.plain)
                }
            }
            Button {
                envEditor = PagesEnvEditorState(
                    environment: environment,
                    name: "",
                    value: "",
                    isSecret: false
                )
            } label: {
                Label("新增变量", systemImage: "plus")
            }
            Text("Secret 只写不回显；保存后需要重新部署才生效。变量值不会进入远程日志或操作历史。")
                .font(.caption2)
                .foregroundColor(.secondary)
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

struct PagesEnvEditorState: Identifiable {
    let id = UUID()
    let environment: String
    let name: String
    let value: String
    let isSecret: Bool
}

private struct PagesEnvEditorView: View {
    let state: PagesEnvEditorState
    let onSave: (String, String, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var value: String
    @State private var isSecret: Bool

    init(state: PagesEnvEditorState, onSave: @escaping (String, String, Bool) -> Void) {
        self.state = state
        self.onSave = onSave
        _name = State(initialValue: state.name)
        _value = State(initialValue: state.value)
        _isSecret = State(initialValue: state.isSecret)
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text(state.environment == "production" ? "Production" : "Preview")) {
                    TextField("变量名", text: $name)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                    if isSecret {
                        SecureField("Secret 值（不回显）", text: $value)
                    } else {
                        TextField("变量值", text: $value)
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                    }
                    Toggle("作为 Secret 保存", isOn: $isSecret)
                }
                Section {
                    Text("保存后需要重新部署才生效。不要把 Secret 发到聊天里。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle(state.name.isEmpty ? "新增变量" : "编辑变量")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        onSave(
                            name.trimmingCharacters(in: .whitespaces),
                            value,
                            isSecret
                        )
                        dismiss()
                    }
                    .disabled(
                        name.trimmingCharacters(in: .whitespaces).isEmpty
                            || value.isEmpty
                    )
                }
            }
        }
    }
}

private struct PagesSettingsEditorView: View {
    let onSave: (String, String, String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var branch: String
    @State private var command: String
    @State private var destination: String
    @State private var root: String

    init(
        project: CFPagesProjectDetail,
        onSave: @escaping (String, String, String, String) -> Void
    ) {
        self.onSave = onSave
        _branch = State(initialValue:
            project.productionBranch
                ?? project.source?.config?.productionBranch
                ?? ""
        )
        _command = State(initialValue: project.buildConfig?.buildCommand ?? "")
        _destination = State(initialValue: project.buildConfig?.destinationDir ?? "")
        _root = State(initialValue: project.buildConfig?.rootDir ?? "")
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("项目设置")) {
                    TextField("生产分支", text: $branch)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                    TextField("构建命令", text: $command)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                    TextField("输出目录", text: $destination)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                    TextField("根目录", text: $root)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }
                Section {
                    Text("直接上传型项目可能不接受构建配置修改，接口报错会原样显示。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("项目设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        onSave(branch, command, destination, root)
                        dismiss()
                    }
                }
            }
        }
    }
}
