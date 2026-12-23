import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class R2ObjectsViewModel: ObservableObject {
    @Published var prefixes: [String] = []
    @Published var objects: [R2ObjectItem] = []
    @Published var currentPrefix = ""
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var toast: String?
    @Published var hasCredentials = false
    @Published var transferText: String?
    @Published var transferProgress: Double?
    @Published var nextToken: String?
    @Published var metadataText: String?

    let api: CloudflareAPI
    let cloudflareAccountID: String
    let currentAccountID: String
    let bucketName: String
    let publicBaseURL: String?
    private var client: R2S3Client?

    init(
        api: CloudflareAPI,
        cloudflareAccountID: String,
        currentAccountID: String,
        bucketName: String,
        publicBaseURL: String?
    ) {
        self.api = api
        self.cloudflareAccountID = cloudflareAccountID
        self.currentAccountID = currentAccountID
        self.bucketName = bucketName
        self.publicBaseURL = publicBaseURL
        refreshCredentials()
    }

    func refreshCredentials() {
        if let credentials = R2S3CredentialStore.load(
            cloudflareAccountID: cloudflareAccountID
        ) {
            client = R2S3Client(
                accountID: cloudflareAccountID,
                credentials: credentials
            )
            hasCredentials = true
        } else {
            client = nil
            hasCredentials = false
        }
    }

    func saveCredentials(accessKeyID: String, secretAccessKey: String) -> Bool {
        let credentials = R2S3Credentials(
            accessKeyID: accessKeyID,
            secretAccessKey: secretAccessKey
        )
        guard credentials.isComplete else { return false }
        let ok = R2S3CredentialStore.save(
            credentials,
            cloudflareAccountID: cloudflareAccountID
        )
        if ok {
            refreshCredentials()
            showToast("R2 S3 凭证已存钥匙串")
        }
        return ok
    }

    func deleteCredentials() {
        R2S3CredentialStore.delete(cloudflareAccountID: cloudflareAccountID)
        refreshCredentials()
        prefixes = []
        objects = []
        showToast("已删除本机保存的 R2 S3 凭证")
    }

    func load(prefix: String? = nil, append: Bool = false) async {
        guard let client = client else { return }
        if let prefix = prefix {
            currentPrefix = prefix
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await client.listObjects(
                bucket: bucketName,
                prefix: currentPrefix,
                continuationToken: append ? nextToken : nil
            )
            if append {
                prefixes.append(contentsOf: result.prefixes)
                objects.append(contentsOf: result.objects)
            } else {
                prefixes = result.prefixes
                objects = result.objects.filter { $0.key != currentPrefix }
            }
            nextToken = result.isTruncated ? result.nextContinuationToken : nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func openPrefix(_ prefix: String) async {
        await load(prefix: prefix)
    }

    func goUp() async {
        guard !currentPrefix.isEmpty else { return }
        var parts = currentPrefix.split(separator: "/").map(String.init)
        if !parts.isEmpty { parts.removeLast() }
        let parent = parts.isEmpty ? "" : parts.joined(separator: "/") + "/"
        await load(prefix: parent)
    }

    func upload(fileURL: URL) async {
        guard let client = client else { return }
        let needsAccess = fileURL.startAccessingSecurityScopedResource()
        defer {
            if needsAccess { fileURL.stopAccessingSecurityScopedResource() }
        }
        let fileName = fileURL.lastPathComponent
        let key = currentPrefix + fileName
        let size = (try? FileManager.default.attributesOfItem(
            atPath: fileURL.path
        )[.size] as? NSNumber)?.int64Value ?? 0
        if size > 500 * 1024 * 1024 {
            errorMessage = "文件超过 500 MB，手机端单次上传不建议这么大，请用电脑或分片上传工具。"
            return
        }
        transferText = "正在上传 \(fileName)（\(R2BucketDetailView.byteText(Double(size)))）"
        transferProgress = 0
        let started = Date()
        do {
            let contentType = UTType(filenameExtension: fileURL.pathExtension)?
                .preferredMIMEType
            try await client.uploadObject(
                bucket: bucketName,
                key: key,
                fileURL: fileURL,
                contentType: contentType
            ) { [weak self] value in
                Task { @MainActor in self?.transferProgress = value }
            }
            api.recordHistory(
                kind: "r2_object_upload",
                title: "上传 R2 对象",
                detail: "桶 \(bucketName) 上传 1 个文件（\(R2BucketDetailView.byteText(Double(size)))）",
                reversible: false
            )
            RemoteLog.shared.log(
                event: "r2_object_uploaded",
                durationMs: Int(Date().timeIntervalSince(started) * 1000),
                count: 1
            )
            showToast("上传完成")
            await load()
        } catch {
            if (error as NSError).code != NSURLErrorCancelled {
                errorMessage = "上传失败：\(error.localizedDescription)"
            }
        }
        transferText = nil
        transferProgress = nil
    }

    func download(_ object: R2ObjectItem) async -> URL? {
        guard let client = client else { return nil }
        if object.size > 500 * 1024 * 1024 {
            errorMessage = "对象超过 500 MB，手机端下载可能很慢或空间不足，已取消。"
            return nil
        }
        transferText = "正在下载 \(object.displayName)"
        transferProgress = 0
        defer {
            transferText = nil
            transferProgress = nil
        }
        do {
            let url = try await client.downloadObject(
                bucket: bucketName,
                key: object.key
            ) { [weak self] value in
                Task { @MainActor in self?.transferProgress = value }
            }
            RemoteLog.shared.log(event: "r2_object_downloaded", count: 1)
            return url
        } catch {
            if (error as NSError).code != NSURLErrorCancelled {
                errorMessage = "下载失败：\(error.localizedDescription)"
            }
            return nil
        }
    }

    func delete(_ object: R2ObjectItem) async {
        guard let client = client else { return }
        do {
            try await client.deleteObject(bucket: bucketName, key: object.key)
            api.recordHistory(
                kind: "r2_object_delete",
                title: "删除 R2 对象",
                detail: "桶 \(bucketName) 删除 1 个对象",
                reversible: false
            )
            RemoteLog.shared.log(event: "r2_object_deleted", count: 1)
            showToast("已删除")
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func showMetadata(_ object: R2ObjectItem) async {
        guard let client = client else { return }
        do {
            let metadata = try await client.headObject(
                bucket: bucketName,
                key: object.key
            )
            var lines = ["键：\(object.key)"]
            if let type = metadata.contentType { lines.append("类型：\(type)") }
            if let length = metadata.contentLength {
                lines.append("大小：\(R2BucketDetailView.byteText(Double(length)))")
            }
            if let etag = metadata.etag { lines.append("ETag：\(etag)") }
            if let modified = metadata.lastModified {
                lines.append("修改时间：\(modified)")
            }
            for (key, value) in metadata.customMetadata.sorted(by: { $0.key < $1.key }) {
                lines.append("\(key)：\(value)")
            }
            metadataText = lines.joined(separator: "\n")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func cancelTransfer() {
        client?.cancelCurrentTransfer()
        transferText = nil
        transferProgress = nil
    }

    func publicURL(for object: R2ObjectItem) -> String? {
        guard let base = publicBaseURL else { return nil }
        let encodedKey = object.key
            .split(separator: "/", omittingEmptySubsequences: false)
            .map {
                String($0).addingPercentEncoding(
                    withAllowedCharacters: .urlPathAllowed
                ) ?? String($0)
            }
            .joined(separator: "/")
        return "\(base)/\(encodedKey)"
    }

    func showToast(_ message: String) {
        toast = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if toast == message { toast = nil }
        }
    }
}

struct R2ObjectsView: View {
    @StateObject private var vm: R2ObjectsViewModel
    @State private var showCredentialEditor = false
    @State private var showImporter = false
    @State private var pendingDelete: R2ObjectItem?
    @State private var shareItem: R2ShareItem?

    init(
        api: CloudflareAPI,
        cloudflareAccountID: String,
        currentAccountID: String,
        bucketName: String,
        publicBaseURL: String?
    ) {
        _vm = StateObject(wrappedValue: R2ObjectsViewModel(
            api: api,
            cloudflareAccountID: cloudflareAccountID,
            currentAccountID: currentAccountID,
            bucketName: bucketName,
            publicBaseURL: publicBaseURL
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
            if !vm.hasCredentials {
                Section(header: Text("需要 R2 S3 凭证")) {
                    Text("Cloudflare 管理 API 不能直接列/传/删对象，对象操作走 R2 的 S3 兼容接口，需要单独的 Access Key ID 与 Secret Access Key。")
                        .font(.caption)
                    Text("创建位置：Cloudflare 控制台 → R2 → 管理 R2 API 令牌 → 创建令牌，权限选 Object Read & Write（可限定到本桶）。Secret 只显示一次，填进本 App 后存钥匙串，不要发到聊天里。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Button("填写 R2 S3 凭证") { showCredentialEditor = true }
                }
            } else {
                Section {
                    HStack {
                        Image(systemName: "folder")
                            .foregroundColor(CFTheme.orange)
                        Text(vm.currentPrefix.isEmpty ? "根目录" : vm.currentPrefix)
                            .font(.caption)
                            .lineLimit(2)
                        Spacer()
                        if !vm.currentPrefix.isEmpty {
                            Button("上一级") {
                                Task { await vm.goUp() }
                            }
                            .font(.caption)
                        }
                    }
                    if let transferText = vm.transferText {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(transferText).font(.caption)
                            if let progress = vm.transferProgress {
                                ProgressView(value: progress)
                            }
                            Button("取消传输", role: .destructive) {
                                vm.cancelTransfer()
                            }
                            .font(.caption)
                        }
                    }
                }

                if !vm.prefixes.isEmpty {
                    Section(header: Text("文件夹（\(vm.prefixes.count)）")) {
                        ForEach(vm.prefixes, id: \.self) { prefix in
                            Button {
                                Task { await vm.openPrefix(prefix) }
                            } label: {
                                HStack {
                                    Image(systemName: "folder.fill")
                                        .foregroundColor(CFTheme.orange)
                                    Text(folderName(prefix))
                                        .foregroundColor(.primary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }

                Section(header: Text("对象（\(vm.objects.count)）")) {
                    if vm.objects.isEmpty && !vm.isLoading {
                        Text("此目录暂无对象").font(.caption).foregroundColor(.secondary)
                    }
                    ForEach(vm.objects) { object in
                        objectRow(object)
                    }
                    if vm.nextToken != nil {
                        Button("加载更多") {
                            Task { await vm.load(append: true) }
                        }
                    }
                }

                Section {
                    Button {
                        showImporter = true
                    } label: {
                        Label("上传文件到当前目录", systemImage: "arrow.up.doc")
                    }
                    Button("更换 R2 S3 凭证") { showCredentialEditor = true }
                    Button("删除本机保存的 R2 S3 凭证", role: .destructive) {
                        vm.deleteCredentials()
                    }
                }
            }

            if vm.isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .navigationTitle("对象 · \(vm.bucketName)")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .task {
            if vm.hasCredentials {
                await vm.load()
            }
        }
        .refreshable {
            if vm.hasCredentials {
                await vm.load()
            }
        }
        .cfToast(vm.toast)
        .alert("操作失败", isPresented: errorBinding) {
            Button("好", role: .cancel) {}
        } message: {
            Text(vm.errorMessage ?? "")
        }
        .alert(
            "对象元数据",
            isPresented: Binding(
                get: { vm.metadataText != nil },
                set: { if !$0 { vm.metadataText = nil } }
            )
        ) {
            Button("好", role: .cancel) {}
        } message: {
            Text(vm.metadataText ?? "")
        }
        .confirmationDialog(
            "删除此对象？",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let object = pendingDelete {
                    Task { await vm.delete(object) }
                }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("将永久删除「\(pendingDelete?.key ?? "")」，不可撤销。")
        }
        .sheet(isPresented: $showCredentialEditor) {
            R2CredentialEditorView { access, secret in
                if vm.saveCredentials(accessKeyID: access, secretAccessKey: secret) {
                    Task { await vm.load() }
                    return true
                }
                return false
            }
        }
        .sheet(item: $shareItem) { item in
            R2ActivityView(items: [item.url])
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    Task { await vm.upload(fileURL: url) }
                }
            case .failure(let error):
                vm.errorMessage = error.localizedDescription
            }
        }
    }

    private func objectRow(_ object: R2ObjectItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: "doc")
                    .foregroundColor(.secondary)
                Text(object.displayName)
                    .font(.subheadline)
                    .lineLimit(2)
                Spacer()
                Text(R2BucketDetailView.byteText(Double(object.size)))
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            if let modified = object.lastModified {
                Text(String(modified.prefix(19)).replacingOccurrences(of: "T", with: " "))
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            HStack(spacing: 14) {
                Button("下载") {
                    Task {
                        if let url = await vm.download(object) {
                            shareItem = R2ShareItem(url: url)
                        }
                    }
                }
                Button("元数据") {
                    Task { await vm.showMetadata(object) }
                }
                if let publicURL = vm.publicURL(for: object) {
                    Button("复制公开链接") {
                        UIPasteboard.general.string = publicURL
                        vm.showToast("公开链接已复制")
                    }
                }
                Button("删除", role: .destructive) {
                    pendingDelete = object
                }
            }
            .font(.caption)
        }
        .padding(.vertical, 2)
    }

    private func folderName(_ prefix: String) -> String {
        let trimmed = prefix.hasSuffix("/") ? String(prefix.dropLast()) : prefix
        return trimmed.split(separator: "/").last.map(String.init) ?? prefix
    }
}

struct R2ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

private struct R2ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(
        _ uiViewController: UIActivityViewController,
        context: Context
    ) {}
}

private struct R2CredentialEditorView: View {
    let onSave: (String, String) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var accessKeyID = ""
    @State private var secretAccessKey = ""
    @State private var showError = false

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("R2 S3 凭证")) {
                    TextField("Access Key ID", text: $accessKeyID)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                    SecureField("Secret Access Key", text: $secretAccessKey)
                }
                Section {
                    Text("在 Cloudflare 控制台 R2 → 管理 R2 API 令牌创建，权限 Object Read & Write，可限定桶。凭证只存本机钥匙串，按 Cloudflare 账户隔离，不上报远程日志。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    if showError {
                        Text("保存失败：请检查两项都已填写。")
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                }
            }
            .navigationTitle("R2 S3 凭证")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        if onSave(accessKeyID, secretAccessKey) {
                            dismiss()
                        } else {
                            showError = true
                        }
                    }
                    .disabled(accessKeyID.isEmpty || secretAccessKey.isEmpty)
                }
            }
        }
    }
}
