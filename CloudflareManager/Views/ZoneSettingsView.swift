import SwiftUI

/// 域名级设置：暂停、开发模式、SSL、Always HTTPS 等
struct ZoneSettingsView: View {
    @StateObject private var vm: ZoneSettingsViewModel
    private let api: CloudflareAPI
    private let zone: CFZone

    @State private var showPauseConfirm = false
    @State private var pendingPause = false

    init(api: CloudflareAPI, zone: CFZone) {
        self.api = api
        self.zone = zone
        _vm = StateObject(wrappedValue: ZoneSettingsViewModel(api: api, zone: zone))
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )
    }

    private var sslOptions: [(value: String, label: String)] {
        [
            ("off", "关闭"),
            ("flexible", "灵活"),
            ("full", "完全"),
            ("strict", "完全（严格）")
        ]
    }

    var body: some View {
        List {
            Section(header: Text("域名状态")) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(vm.zone.name)
                            .font(.subheadline.weight(.semibold))
                        Text(vm.zone.status)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    StatusPill(
                        text: vm.zone.paused ? "已暂停" : "活跃",
                        color: vm.zone.paused ? .orange : .green,
                        systemImage: vm.zone.paused ? "pause.circle" : "checkmark.circle.fill"
                    )
                }

                Button {
                    pendingPause = !vm.zone.paused
                    showPauseConfirm = true
                } label: {
                    HStack {
                        Label(vm.zone.paused ? "恢复域名解析" : "暂停域名解析",
                              systemImage: vm.zone.paused ? "play.circle" : "pause.circle")
                        Spacer()
                    }
                    .foregroundColor(vm.zone.paused ? .green : .orange)
                }
            }

            Section(header: Text("开关"), footer: Text("开发模式会临时绕过缓存，便于调试，最长 3 小时。")) {
                Toggle("开发模式", isOn: onOffBinding(for: "development_mode"))
                Toggle("始终使用 HTTPS", isOn: onOffBinding(for: "always_use_https"))
                Toggle("自动 HTTPS 重写", isOn: onOffBinding(for: "automatic_https_rewrites"))
                Toggle("始终在线（IPv6）", isOn: onOffBinding(for: "ipv6"))
            }

            Section(header: Text("SSL 加密模式"), footer: Text("严格模式要求源站配置有效证书。修改后需等待 Cloudflare 生效。")) {
                Picker("SSL 模式", selection: sslBinding) {
                    ForEach(sslOptions, id: \.value) { option in
                        Text(option.label).tag(option.value)
                    }
                }
            }

            if !vm.settings.isEmpty {
                Section(header: Text("其他设置（\(vm.settings.count)）")) {
                    ForEach(vm.settings.filter {
                        !["development_mode", "always_use_https", "automatic_https_rewrites", "ipv6", "ssl"].contains($0.id)
                    }) { setting in
                        HStack {
                            Text(setting.id.replacingOccurrences(of: "_", with: " "))
                                .font(.caption)
                            Spacer()
                            Text(setting.value.description)
                                .font(.caption.weight(.medium))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }

            Section(header: Text("更多管理"),
                    footer: Text("这些设置修改后通常立即生效，部分需等待 Cloudflare 全网同步。")) {
                NavigationLink(destination: SecurityEmergencyView(api: api, zone: zone)) {
                    Label("安全与应急", systemImage: "shield.lefthalf.filled")
                }
                NavigationLink(destination: SSLCertificatesView(api: api, zone: zone)) {
                    Label("SSL 与证书", systemImage: "lock.shield")
                }
                NavigationLink(destination: CachePerformanceView(api: api, zone: zone)) {
                    Label("缓存与性能", systemImage: "speedometer")
                }
            }
        }
        .navigationTitle("域名设置")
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
        .alert(vm.zone.paused ? "恢复解析" : "暂停解析", isPresented: $showPauseConfirm) {
            Button("取消", role: .cancel) {}
            Button(vm.zone.paused ? "恢复" : "暂停", role: .destructive) {
                Task { await setPaused(pendingPause) }
            }
        } message: {
            Text(vm.zone.paused
                 ? "恢复后 \(vm.zone.name) 的 DNS 解析将重新生效。"
                 : "暂停后 \(vm.zone.name) 将停止 DNS 解析，网站会无法访问。")
        }
    }

    private func onOffBinding(for id: String) -> Binding<Bool> {
        Binding(
            get: { vm.setting(id)?.value.description == "on" },
            set: { newValue in
                Task { await vm.update(id: id, value: .string(newValue ? "on" : "off")) }
            }
        )
    }

    private var sslBinding: Binding<String> {
        Binding(
            get: { vm.setting("ssl")?.value.description ?? "off" },
            set: { newValue in
                Task { await vm.update(id: "ssl", value: .string(newValue)) }
            }
        )
    }

    private func setPaused(_ paused: Bool) async {
        await vm.setPaused(paused)
    }
}
