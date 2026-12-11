import SwiftUI

struct ZoneListView: View {
    @StateObject private var vm: ZoneListViewModel
    @Binding var showAccountManager: Bool
    let accountName: String

    @State private var search = ""
    @State private var showVerifyResult = false
    @State private var verifyMessage = ""

    init(api: CloudflareAPI, accountName: String, showAccountManager: Binding<Bool>) {
        _vm = StateObject(wrappedValue: ZoneListViewModel(api: api))
        self.accountName = accountName
        _showAccountManager = showAccountManager
    }

    private var filtered: [CFZone] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return vm.zones }
        return vm.zones.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )
    }

    var body: some View {
        NavigationView {
            ZStack {
                List {
                    Section {
                        HStack(spacing: 12) {
                            BrandBadge(icon: "person.crop.circle.fill", side: 42)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("当前账号")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Text(accountName)
                                    .font(.subheadline.weight(.semibold))
                            }
                            Spacer()
                            Text("\(vm.zones.count) 个域名")
                                .font(.caption.weight(.medium))
                                .foregroundColor(CFTheme.orange)
                        }
                        .padding(.vertical, 2)
                    }

                    if filtered.isEmpty && !vm.isLoading {
                        Section {
                            if let error = vm.errorMessage {
                                StatePlaceholder(
                                    icon: "exclamationmark.triangle",
                                    title: "加载失败",
                                    detail: error,
                                    tint: .orange
                                ) {
                                    Task { await vm.load() }
                                }
                            } else {
                                StatePlaceholder(
                                    icon: vm.zones.isEmpty ? "globe.americas" : "magnifyingglass",
                                    title: vm.zones.isEmpty ? "没有找到域名" : "无匹配域名",
                                    detail: vm.zones.isEmpty ? "请确认凭证已授予 Zone:Zone:Read 权限" : "换个关键词试试",
                                    tint: CFTheme.orange
                                )
                            }
                        }
                    }

                    ForEach(filtered) { zone in
                        NavigationLink(destination: DNSRecordListView(zone: zone, api: vm.api)) {
                            HStack(spacing: 12) {
                                BrandBadge(
                                    icon: zone.paused ? "pause.fill" : "globe.americas.fill",
                                    side: 40,
                                    gradient: zone.paused
                                        ? LinearGradient(colors: [.gray.opacity(0.6), .gray.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                        : CFTheme.brand
                                )
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(zone.name)
                                        .font(.subheadline.weight(.semibold))
                                    StatusPill(
                                        text: zone.paused ? "已暂停" : "活跃",
                                        color: zone.paused ? .orange : .green,
                                        systemImage: zone.paused ? "pause.circle" : "checkmark.circle.fill"
                                    )
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.secondary.opacity(0.5))
                            }
                            .padding(.vertical, 5)
                        }
                    }
                }

                if vm.isLoading && vm.zones.isEmpty {
                    ProgressView()
                }
            }
            .navigationTitle(accountName)
            .searchable(text: $search, prompt: "搜索域名")
            .refreshable { await vm.load() }
            .task { await vm.load() }
            .alert("加载失败", isPresented: errorBinding) {
                Button("重试") {
                    Task { await vm.load() }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text(vm.errorMessage ?? "")
            }
            .alert("凭证检测", isPresented: $showVerifyResult) {
                Button("好", role: .cancel) {}
            } message: {
                Text(verifyMessage)
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { showAccountManager = true } label: {
                        Image(systemName: "person.crop.circle")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task {
                            let message = await vm.verify()
                            verifyMessage = message ?? "凭证有效，接口连接正常"
                            showVerifyResult = true
                        }
                    } label: {
                        Image(systemName: "checkmark.shield")
                    }
                }
            }
        }
    }
}
