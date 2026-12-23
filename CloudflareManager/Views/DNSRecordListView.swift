import SwiftUI

struct DNSRecordListView: View {
    let zone: CFZone
    let api: CloudflareAPI

    @StateObject private var vm: DNSRecordViewModel
    @State private var showAdd = false
    @State private var editing: CFDNSRecord?
    @State private var showPurgeConfirm = false
    @State private var showImportExport = false
    @State private var showSettings = false
    @State private var showSecurity = false
    @State private var showDomainTools = false
    @State private var showEmailRouting = false
    @State private var showModernRules = false
    @State private var showAnalytics = false
    @State private var search = ""
    @State private var selection = Set<String>()
    @State private var showBatchDeleteConfirm = false
    @State private var deletingRecord: CFDNSRecord?

    init(zone: CFZone, api: CloudflareAPI) {
        self.zone = zone
        self.api = api
        _vm = StateObject(wrappedValue: DNSRecordViewModel(api: api, zoneID: zone.id, zoneName: zone.name))
    }

    private var filtered: [CFDNSRecord] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return vm.records }
        return vm.records.filter {
            $0.name.localizedCaseInsensitiveContains(query) ||
            $0.content.localizedCaseInsensitiveContains(query) ||
            $0.type.localizedCaseInsensitiveContains(query)
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )
    }

    var body: some View {
        List {
            Section(header: Text("共 \(vm.records.count) 条记录")) {
                ForEach(filtered) { record in
                    HStack(spacing: 11) {
                        if !selection.isEmpty {
                            Image(systemName: selection.contains(record.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(selection.contains(record.id) ? CFTheme.orange : .secondary)
                                .onTapGesture { toggle(record) }
                        }

                        Text(record.type)
                            .font(.caption2.bold())
                            .frame(minWidth: 40)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 5)
                            .background(CFTheme.typeColor(record.type).opacity(0.14))
                            .foregroundColor(CFTheme.typeColor(record.type))
                            .cornerRadius(7)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(record.name)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            Text(record.content)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }

                        Spacer()

                        if record.proxied == true {
                            StatusPill(text: "代理", color: CFTheme.orange, systemImage: "cloud.fill")
                        }
                    }
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if selection.isEmpty {
                            editing = record
                        } else {
                            toggle(record)
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            deletingRecord = record
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .navigationTitle(zone.name)
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .searchable(text: $search, prompt: "搜索名称 / 内容 / 类型")
        .task { await vm.load() }
        .refreshable { await vm.load() }
        .cfToast(vm.toast)
        .alert("清除缓存", isPresented: $showPurgeConfirm) {
            Button("取消", role: .cancel) {}
            Button("确认清除", role: .destructive) {
                Task { await vm.purge() }
            }
        } message: {
            Text("将清除 \(zone.name) 的全部缓存，此操作不可撤销。")
        }
        .alert("批量删除", isPresented: $showBatchDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除 \(selection.count) 条", role: .destructive) {
                Task {
                    await vm.deleteMany(vm.records.filter { selection.contains($0.id) })
                    selection.removeAll()
                }
            }
        } message: {
            Text("将删除选中的 \(selection.count) 条 DNS 记录，此操作不可撤销。")
        }

        .alert("删除 DNS 记录", isPresented: Binding(
            get: { deletingRecord != nil },
            set: { if !$0 { deletingRecord = nil } }
        )) {
            Button("取消", role: .cancel) { deletingRecord = nil }
            Button("删除", role: .destructive) {
                if let record = deletingRecord {
                    deletingRecord = nil
                    Task { await vm.delete(record) }
                }
            }
        } message: {
            Text("删除前会自动保存 DNS 快照，可在操作历史恢复。确定删除这条记录吗？")
        }
        .alert("操作失败", isPresented: errorBinding) {
            Button("好", role: .cancel) {}
        } message: {
            Text(vm.errorMessage ?? "")
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: 14) {
                    Menu {
                        Button { showDomainTools = true } label: {
                            Label("域名工具", systemImage: "wrench.and.screwdriver")
                        }
                        Button { showEmailRouting = true } label: {
                            Label("Email Routing", systemImage: "envelope")
                        }
                        Button { showModernRules = true } label: {
                            Label("现代规则", systemImage: "shield.lefthalf.filled")
                        }
                        Button { showAnalytics = true } label: {
                            Label("Zone 分析", systemImage: "chart.bar")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape")
                    }
                    Button { showSecurity = true } label: {
                        Image(systemName: "shield")
                    }
                    Button { showImportExport = true } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    Button { showPurgeConfirm = true } label: {
                        Image(systemName: "flame").foregroundColor(.orange)
                    }
                    Button { showAdd = true } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                }
            }
            ToolbarItem(placement: .navigationBarLeading) {
                if !vm.records.isEmpty {
                    Button(selection.isEmpty ? "选择" : "取消") {
                        if selection.isEmpty {
                            selection = Set(vm.records.map { $0.id })
                        } else {
                            selection.removeAll()
                        }
                    }
                }
            }
            ToolbarItem(placement: .bottomBar) {
                if !selection.isEmpty {
                    Button(role: .destructive) { showBatchDeleteConfirm = true } label: {
                        Label("删除选中 \(selection.count) 条", systemImage: "trash")
                    }
                }
            }
        }
        .sheet(isPresented: $showAdd) {
            DNSRecordEditView(zone: zone, api: api, record: nil) {
                Task { await vm.load() }
            }
        }
        .sheet(item: $editing) { record in
            DNSRecordEditView(zone: zone, api: api, record: record) {
                Task { await vm.load() }
            }
        }
        .sheet(isPresented: $showImportExport) {
            DNSImportView(zone: zone, vm: vm)
        }
        .sheet(isPresented: $showSettings) {
            NavigationView {
                ZoneSettingsView(api: api, zone: zone)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("完成") { showSettings = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $showSecurity) {
            NavigationView {
                SecurityView(api: api, zone: zone)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("完成") { showSecurity = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $showDomainTools) {
            NavigationView {
                DomainToolsView(api: api, zone: zone)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("完成") { showDomainTools = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $showEmailRouting) {
            NavigationView {
                EmailRoutingView(api: api, zone: zone)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("完成") { showEmailRouting = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $showModernRules) {
            NavigationView {
                ModernRulesView(api: api, zone: zone)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("完成") { showModernRules = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $showAnalytics) {
            NavigationView {
                ZoneAnalyticsView(api: api, zone: zone)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("完成") { showAnalytics = false }
                        }
                    }
            }
        }
    }

    private func toggle(_ record: CFDNSRecord) {
        if selection.contains(record.id) {
            selection.remove(record.id)
        } else {
            selection.insert(record.id)
        }
    }
}
