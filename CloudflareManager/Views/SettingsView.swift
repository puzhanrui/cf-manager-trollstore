import SwiftUI
import UIKit

/// 应用设置：外观、安全、远程日志、历史、版本与诊断入口
struct SettingsView: View {
    let api: CloudflareAPI
    let accounts: [CFAccount]
    let currentAccountID: String

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var appLock: AppLockManager
    @ObservedObject private var remoteLog = RemoteLog.shared

    @State private var endpointText = ""
    @State private var endpointMessage: String?
    @State private var logTestMessage: String?
    @State private var isTestingLog = false
    @State private var updateMessage: String?
    @State private var latestReleaseURL: URL?
    @State private var isCheckingUpdate = false

    init(api: CloudflareAPI, accounts: [CFAccount] = [], currentAccountID: String = "") {
        self.api = api
        self.accounts = accounts
        self.currentAccountID = currentAccountID
    }

    private let themeOptions: [(value: Int, label: String)] = [
        (0, "跟随系统"),
        (1, "浅色"),
        (2, "深色")
    ]

    var body: some View {
        List {
            Section(header: Text("外观"), footer: Text("选择「跟随系统」时，App 会随 iOS 的浅色/深色模式自动切换。")) {
                ForEach(themeOptions, id: \.value) { option in
                    Button {
                        settings.setThemeMode(option.value)
                    } label: {
                        HStack {
                            Text(option.label).foregroundColor(.primary)
                            Spacer()
                            if settings.themeMode == option.value {
                                Image(systemName: "checkmark").foregroundColor(CFTheme.orange)
                            }
                        }
                    }
                }
            }

            Section(
                header: Text("安全"),
                footer: Text("应用锁默认关闭。开启或关闭前都会先验证 Face ID、Touch ID 或设备密码；切到后台会遮挡内容。")
            ) {
                Toggle("应用锁", isOn: Binding(
                    get: { appLock.isEnabled },
                    set: { newValue in
                        Task { _ = await appLock.setEnabled(newValue) }
                    }
                ))
                Picker("锁定时间", selection: Binding(
                    get: { appLock.timeoutSeconds },
                    set: { appLock.setTimeout($0) }
                )) {
                    Text("立即").tag(0)
                    Text("1 分钟后").tag(60)
                    Text("5 分钟后").tag(300)
                }
                .disabled(!appLock.isEnabled)
                if let error = appLock.lastError {
                    Text(error).font(.caption).foregroundColor(.red)
                }
            }

            Section(header: Text("工具")) {
                NavigationLink(destination: GlobalSearchView(accounts: accounts)) {
                    Label("全局搜索", systemImage: "magnifyingglass")
                }
                NavigationLink(destination: HistoryView(api: api, currentAccountID: currentAccountID)) {
                    Label("操作历史与 DNS 快照", systemImage: "clock.arrow.circlepath")
                }
            }

            Section(
                header: Text("远程日志"),
                footer: Text("只上报启动、页面、操作结果、Cloudflare 错误码、耗时和数量；不报 Token、DNS 记录值、Worker 源码、KV 值或 Secrets。断网时在本机排队，恢复后补发。")
            ) {
                Toggle("自动上报", isOn: Binding(
                    get: { remoteLog.isEnabled },
                    set: { remoteLog.setEnabled($0) }
                ))

                VStack(alignment: .leading, spacing: 6) {
                    Text("日志 Endpoint")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    TextField("https://example.com", text: $endpointText)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .keyboardType(.URL)
                        .font(.caption)
                    HStack {
                        Button("保存 Endpoint") {
                            if remoteLog.setEndpointOverride(endpointText) {
                                endpointText = remoteLog.effectiveEndpoint
                                endpointMessage = "已保存，之后日志发到这个地址。"
                            } else {
                                endpointMessage = "Endpoint 必须是有效的 https:// 地址。"
                            }
                        }
                        Spacer()
                        Button("恢复构建默认") {
                            _ = remoteLog.setEndpointOverride("")
                            endpointText = remoteLog.effectiveEndpoint
                            endpointMessage = "已恢复构建默认 Endpoint。"
                        }
                    }
                    .font(.caption)
                    if let endpointMessage = endpointMessage {
                        Text(endpointMessage).font(.caption2).foregroundColor(.secondary)
                    }
                }

                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("设备号").font(.caption).foregroundColor(.secondary)
                        Text(remoteLog.deviceID)
                            .font(.caption2.monospaced())
                            .lineLimit(1)
                    }
                    Spacer()
                    Button {
                        UIPasteboard.general.string = remoteLog.deviceID
                        logTestMessage = "设备号已复制"
                    } label: {
                        Label("复制", systemImage: "doc.on.doc")
                            .font(.caption)
                    }
                    .accessibilityLabel("复制设备号")
                }

                infoRow("待发日志", "\(remoteLog.pendingCount) 条")
                infoRow("上报令牌", remoteLog.hasIngestToken ? "构建已注入" : "此构建未注入")
                infoRow("最近成功", remoteLog.lastSuccessAt.map(HistoryView.dateText) ?? "暂无")
                if let failure = remoteLog.lastFailure {
                    Text("最近失败：\(failure)")
                        .font(.caption)
                        .foregroundColor(.orange)
                }
                Button {
                    Task {
                        isTestingLog = true
                        logTestMessage = await remoteLog.sendTest()
                        isTestingLog = false
                    }
                } label: {
                    if isTestingLog {
                        HStack { ProgressView(); Text("正在发送测试…") }
                    } else {
                        Label("发送测试日志", systemImage: "paperplane")
                    }
                }
                .disabled(isTestingLog)
                if let logTestMessage = logTestMessage {
                    Text(logTestMessage).font(.caption).foregroundColor(.secondary)
                }
            }

            Section(header: Text("版本")) {
                infoRow("当前版本", "\(remoteLog.appVersion) (\(remoteLog.buildNumber))")
                Button {
                    Task { await checkUpdate() }
                } label: {
                    if isCheckingUpdate {
                        HStack { ProgressView(); Text("正在检查…") }
                    } else {
                        Label("检查新版", systemImage: "arrow.down.circle")
                    }
                }
                .disabled(isCheckingUpdate)
                if let updateMessage = updateMessage {
                    Text(updateMessage).font(.caption).foregroundColor(.secondary)
                }
                if let latestReleaseURL = latestReleaseURL {
                    Link(destination: latestReleaseURL) {
                        Label("打开 GitHub Release 下载页", systemImage: "safari")
                    }
                }
            }

            Section(header: Text("诊断"),
                    footer: Text("逐一探测当前凭证对各接口的访问权限，定位「功能不可用」的原因。")) {
                NavigationLink(destination: TokenDiagnosticsView(api: api)) {
                    HStack(spacing: 10) {
                        Image(systemName: "stethoscope").foregroundColor(CFTheme.orange)
                        Text("Token 权限自检")
                        Spacer()
                    }
                }
            }
        }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .onAppear {
            endpointText = remoteLog.effectiveEndpoint
            RemoteLog.shared.log(event: "page_view", detail: "settings")
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundColor(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing)
        }
        .font(.caption)
    }

    private func checkUpdate() async {
        isCheckingUpdate = true
        updateMessage = nil
        defer { isCheckingUpdate = false }
        struct Release: Decodable {
            let tagName: String
            let htmlURL: String
            enum CodingKeys: String, CodingKey {
                case tagName = "tag_name"
                case htmlURL = "html_url"
            }
        }
        do {
            let url = URL(string: "https://api.github.com/repos/puzhanrui/cf-manager-trollstore/releases/latest")!
            var request = URLRequest(url: url)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("CF-Manager/\(remoteLog.appVersion)", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw NSError(domain: "CFManagerUpdate", code: (response as? HTTPURLResponse)?.statusCode ?? 0)
            }
            let release = try JSONDecoder().decode(Release.self, from: data)
            latestReleaseURL = URL(string: release.htmlURL)
            let latest = release.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            if Self.compareVersion(latest, remoteLog.appVersion) > 0 {
                updateMessage = "发现新版 v\(latest)，当前 v\(remoteLog.appVersion)。"
            } else {
                updateMessage = "已是最新版 v\(remoteLog.appVersion)（GitHub 最新 v\(latest)）。"
            }
            RemoteLog.shared.log(event: "update_check_completed", detail: "latest=\(latest)")
        } catch {
            updateMessage = "检查失败：\(error.localizedDescription)"
            RemoteLog.shared.log(event: "update_check_failed", level: "error", detail: error.localizedDescription)
        }
    }

    private static func compareVersion(_ lhs: String, _ rhs: String) -> Int {
        let left = lhs.split(separator: ".").map { Int($0) ?? 0 }
        let right = rhs.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(left.count, right.count) {
            let l = index < left.count ? left[index] : 0
            let r = index < right.count ? right[index] : 0
            if l != r { return l > r ? 1 : -1 }
        }
        return 0
    }
}

/// Token 权限自检：显示凭证对各接口的可用性
struct TokenDiagnosticsView: View {
    @StateObject private var vm: TokenDiagnosticsViewModel

    init(api: CloudflareAPI) {
        _vm = StateObject(wrappedValue: TokenDiagnosticsViewModel(api: api))
    }

    var body: some View {
        List {
            Section(header: Text("Token 状态")) {
                if let status = vm.tokenStatus {
                    HStack {
                        Text("状态")
                        Spacer()
                        StatusPill(
                            text: status.status ?? "—",
                            color: status.status == "active" ? .green : .orange
                        )
                    }
                    if let expires = status.expiresOn, !expires.isEmpty {
                        HStack {
                            Text("过期时间")
                            Spacer()
                            Text(String(expires.prefix(10)))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                } else if let msg = vm.tokenMessage {
                    Text("Token 校验接口不可用（可能使用 Global API Key）：\(msg)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else if vm.isRunning {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else {
                    Text("尚未运行").font(.caption).foregroundColor(.secondary)
                }
            }

            Section(header: Text("接口探测（\(vm.checks.count)）")) {
                if vm.isRunning && vm.checks.isEmpty {
                    HStack { Spacer(); ProgressView("正在检测…"); Spacer() }
                }
                ForEach(vm.checks) { check in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Image(systemName: check.passed ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundColor(check.passed ? .green : .red)
                            Text(check.title)
                                .font(.subheadline.weight(.medium))
                        }
                        Text(check.detail)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        if !check.passed {
                            Text(check.message)
                                .font(.caption2)
                                .foregroundColor(.red)
                                .lineLimit(3)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .navigationTitle("Token 权限自检")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    Task { await vm.run() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(vm.isRunning)
            }
        }
        .task { await vm.run() }
    }
}
