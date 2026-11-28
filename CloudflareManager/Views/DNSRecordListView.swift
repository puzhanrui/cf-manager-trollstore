import SwiftUI

struct DNSRecordListView: View {
    let zone: CFZone
    let api: CloudflareAPI

    @StateObject private var vm: DNSRecordViewModel
    @State private var showAdd = false
    @State private var editing: CFDNSRecord?
    @State private var showPurgeConfirm = false

    init(zone: CFZone, api: CloudflareAPI) {
        self.zone = zone
        self.api = api
        _vm = StateObject(wrappedValue: DNSRecordViewModel(api: api, zoneID: zone.id))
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
                ForEach(vm.records) { record in
                    HStack(spacing: 10) {
                        Text(record.type)
                            .font(.caption.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.blue.opacity(0.12))
                            .cornerRadius(5)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(record.name)
                                .font(.subheadline)
                                .lineLimit(1)
                            Text(record.content)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }

                        Spacer()

                        if record.proxied == true {
                            Image(systemName: "cloud.fill")
                                .foregroundColor(.orange)
                                .font(.caption)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { editing = record }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            Task { await vm.delete(record) }
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .navigationTitle(zone.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await vm.load() }
        .refreshable { await vm.load() }
        .overlay(alignment: .bottom) {
            if let toast = vm.toast {
                Text(toast)
                    .font(.footnote)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.78))
                    .foregroundColor(.white)
                    .cornerRadius(16)
                    .padding(.bottom, 24)
                    .transition(.opacity)
            }
        }
        .alert("清除缓存", isPresented: $showPurgeConfirm) {
            Button("取消", role: .cancel) {}
            Button("确认清除", role: .destructive) {
                Task { await vm.purge() }
            }
        } message: {
            Text("将清除 \(zone.name) 的全部缓存，此操作不可撤销。")
        }
        .alert("操作失败", isPresented: errorBinding) {
            Button("好", role: .cancel) {}
        } message: {
            Text(vm.errorMessage ?? "")
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: 16) {
                    Button { showPurgeConfirm = true } label: {
                        Image(systemName: "flame")
                    }
                    Button { showAdd = true } label: {
                        Image(systemName: "plus")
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
    }
}
