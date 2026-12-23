import SwiftUI

/// SSL 与证书：DNSSEC、通用 SSL、证书包、Origin CA、CAA 记录
struct SSLCertificatesView: View {
    @StateObject private var vm: SSLCertificatesViewModel

    @State private var showAddCAA = false
    @State private var newCAAIssuer = "letsencrypt.org"
    @State private var revokingCert: CFOriginCACertificate?
    @State private var deletingCAA: CFDNSRecord?

    init(api: CloudflareAPI, zone: CFZone) {
        _vm = StateObject(wrappedValue: SSLCertificatesViewModel(api: api, zone: zone))
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )
    }

    var body: some View {
        List {
            dnssecSection
            universalSSLSection
            certificatePacksSection
            originCASection
            caaSection
        }
        .navigationTitle("SSL 与证书")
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
        .alert("吊销 Origin CA 证书", isPresented: Binding(
            get: { revokingCert != nil },
            set: { if !$0 { revokingCert = nil } }
        )) {
            Button("取消", role: .cancel) { revokingCert = nil }
            Button("吊销", role: .destructive) {
                if let cert = revokingCert {
                    revokingCert = nil
                    Task { await vm.revokeOriginCert(cert) }
                }
            }
        } message: {
            Text("吊销后使用这张证书的源站可能无法通过验证，且不可恢复。确定吊销吗？")
        }
        .alert("删除 CAA 记录", isPresented: Binding(
            get: { deletingCAA != nil },
            set: { if !$0 { deletingCAA = nil } }
        )) {
            Button("取消", role: .cancel) { deletingCAA = nil }
            Button("删除", role: .destructive) {
                if let record = deletingCAA {
                    deletingCAA = nil
                    Task { await vm.deleteCAA(record) }
                }
            }
        } message: {
            Text("删除后证书颁发限制会改变，确定删除这条 CAA 记录吗？")
        }
        .alert("添加 CAA 记录", isPresented: $showAddCAA) {
            TextField("letsencrypt.org", text: $newCAAIssuer)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
            Button("取消", role: .cancel) {}
            Button("添加") {
                Task { await vm.addCAA(issuer: newCAAIssuer) }
            }
        } message: {
            Text("将添加一条 CAA 记录（0 issue \"机构域名\"）")
        }
    }

    // MARK: - DNSSEC

    private var dnssecSection: some View {
        Section(header: Text("DNSSEC"),
                footer: Text("开启 DNSSEC 可防止 DNS 劫持；需在域名注册商处配置 DS 记录后才完全生效。")) {
            if let dnssec = vm.dnssec {
                HStack {
                    Text("状态")
                    Spacer()
                    StatusPill(
                        text: dnssecStatusLabel(dnssec.status),
                        color: dnssec.status == "active" ? .green : .gray
                    )
                }
                Button {
                    Task { await vm.toggleDNSSEC() }
                } label: {
                    Label(vm.dnssecActive ? "关闭 DNSSEC" : "开启 DNSSEC",
                          systemImage: vm.dnssecActive ? "xmark.shield" : "checkmark.shield")
                        .foregroundColor(vm.dnssecActive ? .red : .green)
                }
                if let records = dnssec.dsRecords, !records.isEmpty {
                    ForEach(records, id: \.uid) { ds in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("DS 记录")
                                .font(.caption.weight(.semibold))
                            Text(dsSummary(ds))
                                .font(.caption2)
                                .foregroundColor(.secondary)
                            Text(ds.digest ?? "")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.secondary)
                                .lineLimit(3)
                        }
                    }
                }
            } else if vm.isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            } else {
                Text("无法读取 DNSSEC 配置（需要 DNSSEC 读取权限）")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    // MARK: - 通用 SSL

    private var universalSSLSection: some View {
        Section(header: Text("通用 SSL 证书"),
                footer: Text("关闭后未使用自定义证书的域名将无法通过 HTTPS 访问。")) {
            if vm.universalEnabled != nil {
                Toggle("启用通用 SSL", isOn: Binding(
                    get: { vm.universalEnabled ?? false },
                    set: { _ in Task { await vm.toggleUniversalSSL() } }
                ))
            } else if vm.isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            } else {
                Text("无法读取通用 SSL 设置（需要 SSL 权限）")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    // MARK: - 证书包

    private var certificatePacksSection: some View {
        Section(header: Text("证书包（\(vm.certPacks.count)）")) {
            if vm.certPacks.isEmpty && !vm.isLoading {
                Text("暂无证书包").font(.caption).foregroundColor(.secondary)
            }
            ForEach(vm.certPacks, id: \.uid) { pack in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(pack.type ?? "certificate")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        StatusPill(
                            text: pack.status ?? "—",
                            color: pack.status == "active" ? .green : .orange
                        )
                    }
                    if let hosts = pack.hosts, !hosts.isEmpty {
                        Text(hosts.joined(separator: ", "))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                    if let certs = pack.certificates, !certs.isEmpty {
                        ForEach(certs, id: \.uid) { cert in
                            HStack {
                                Text((cert.hosts ?? []).joined(separator: ", "))
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                                Spacer()
                                Text(expiryText(cert.expiresOn))
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
                .padding(.vertical, 3)
            }
        }
    }

    // MARK: - 源站证书

    private var originCASection: some View {
        Section(header: Text("源站证书（Origin CA，\(vm.originCerts.count)）"),
                footer: Text("Origin CA 证书仅用于源站与 Cloudflare 间的加密。签发需在控制台生成 CSR，这里支持查看与吊销。")) {
            if vm.originCerts.isEmpty && !vm.isLoading {
                Text("暂无源站证书").font(.caption).foregroundColor(.secondary)
            }
            ForEach(vm.originCerts, id: \.uid) { cert in
                VStack(alignment: .leading, spacing: 3) {
                    Text((cert.hostnames ?? []).joined(separator: ", "))
                        .font(.subheadline.weight(.medium))
                        .lineLimit(2)
                    Text("到期：\(dateText(cert.expiresOn)) · \(cert.requestType ?? "—")")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 2)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        revokingCert = cert
                    } label: {
                        Label("吊销", systemImage: "xmark.seal")
                    }
                }
            }
        }
    }

    // MARK: - CAA

    private var caaSection: some View {
        Section(header: Text("CAA 记录（\(vm.caaRecords.count)）"),
                footer: Text("CAA 记录用于限定哪些证书颁发机构可以为该域名签发证书。")) {
            if vm.caaRecords.isEmpty && !vm.isLoading {
                Text("暂无 CAA 记录").font(.caption).foregroundColor(.secondary)
            }
            ForEach(vm.caaRecords) { record in
                VStack(alignment: .leading, spacing: 2) {
                    Text(record.name)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(record.content)
                        .font(.subheadline)
                        .lineLimit(2)
                }
                .padding(.vertical, 2)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        deletingCAA = record
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                }
            }
            Button {
                newCAAIssuer = "letsencrypt.org"
                showAddCAA = true
            } label: {
                Label("添加 CAA 记录", systemImage: "plus.circle")
            }
        }
    }

    // MARK: - 文案辅助

    private func dsSummary(_ ds: CFDSRecord) -> String {
        let keyTag = ds.keyTag.map { String($0) } ?? "-"
        let algorithm = ds.algorithm.map { String($0) } ?? "-"
        let digestType = ds.digestType.map { String($0) } ?? "-"
        return "Key Tag: \(keyTag) · Algorithm: \(algorithm) · Digest Type: \(digestType)"
    }

    private func dnssecStatusLabel(_ status: String?) -> String {
        switch (status ?? "").lowercased() {
        case "active": return "已启用"
        case "disabled": return "已关闭"
        case "pending": return "待生效"
        default: return status ?? "未知"
        }
    }

    private func dateText(_ raw: String?) -> String {
        guard let raw = raw, !raw.isEmpty else { return "未知" }
        return String(raw.prefix(10))
    }

    private func expiryText(_ raw: String?) -> String {
        guard let raw = raw, !raw.isEmpty else { return "" }
        return String(raw.prefix(10))
    }
}
