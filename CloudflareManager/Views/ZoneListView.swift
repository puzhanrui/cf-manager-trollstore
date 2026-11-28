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
                    if filtered.isEmpty && !vm.isLoading {
                        Section {
                            VStack(spacing: 10) {
                                Image(systemName: vm.errorMessage == nil ? "globe" : "exclamationmark.triangle")
                                    .font(.system(size: 36))
                                    .foregroundColor(vm.errorMessage == nil ? .secondary : .orange)
                                if let error = vm.errorMessage {
                                    Text("加载失败")
                                        .font(.headline)
                                    Text(error)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .multilineTextAlignment(.center)
                                    Button("重试") {
                                        Task { await vm.load() }
                                    }
                                    .buttonStyle(.bordered)
                                } else {
                                    Text(vm.zones.isEmpty ? "没有找到域名" : "无匹配域名")
                                        .foregroundColor(.secondary)
                                    if vm.zones.isEmpty {
                                        Text("请确认凭证已授予 Zone:Zone:Read 权限")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 32)
                        }
                    }

                    ForEach(filtered) { zone in
                        NavigationLink(destination: DNSRecordListView(zone: zone, api: vm.api)) {
                            HStack(spacing: 12) {
                                Image(systemName: zone.paused ? "pause.circle" : "checkmark.seal.fill")
                                    .foregroundColor(zone.paused ? .orange : .green)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(zone.name)
                                        .font(.headline)
                                    Text("状态：\(zone.status)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                if zone.paused {
                                    Text("已暂停")
                                        .font(.caption2)
                                        .foregroundColor(.orange)
                                }
                            }
                            .padding(.vertical, 4)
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
