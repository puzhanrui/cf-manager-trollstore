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
                    NavigationLink(destination: R2BucketsView(vm: vm)) {
                        MoreRow(icon: "externaldrive.fill", color: CFTheme.orange, title: "R2 存储桶", count: vm.r2Buckets.count)
                    }
                    NavigationLink(destination: QueuesView(vm: vm)) {
                        MoreRow(icon: "tray.and.arrow.down.fill", color: .purple, title: "Queues 队列", count: vm.queues.count)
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
    let count: Int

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
            Text("\(count)")
                .font(.caption)
                .foregroundColor(.secondary)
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
        }
        .navigationTitle("R2 存储桶")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .refreshable { await vm.loadEcosystem() }
    }
}

// MARK: - Queues 队列

struct QueuesView: View {
    @ObservedObject var vm: EcosystemViewModel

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
        }
        .navigationTitle("Queues 队列")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .refreshable { await vm.loadEcosystem() }
    }
}
