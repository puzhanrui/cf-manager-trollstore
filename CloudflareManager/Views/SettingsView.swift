import SwiftUI

/// 应用设置：外观（深色模式）与诊断入口
struct SettingsView: View {
    let api: CloudflareAPI
    @EnvironmentObject private var settings: AppSettings

    init(api: CloudflareAPI) {
        self.api = api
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
