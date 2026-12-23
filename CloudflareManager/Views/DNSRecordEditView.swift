import SwiftUI

private struct TTLOption: Identifiable, Hashable {
    let label: String
    let value: Int
    var id: Int { value }
}

struct DNSRecordEditView: View {
    let zone: CFZone
    let api: CloudflareAPI
    let record: CFDNSRecord?
    let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var type: String
    @State private var name: String
    @State private var content: String
    @State private var ttl: Int
    @State private var priority: String
    @State private var proxied: Bool
    @State private var saving = false
    @State private var localError: String?

    private let types = ["A", "AAAA", "CNAME", "MX", "TXT", "NS", "SRV", "CAA"]
    private let ttlOptions: [TTLOption] = [
        TTLOption(label: "自动 (1)", value: 1),
        TTLOption(label: "60 秒", value: 60),
        TTLOption(label: "300 秒", value: 300),
        TTLOption(label: "600 秒", value: 600),
        TTLOption(label: "3600 秒", value: 3600),
        TTLOption(label: "86400 秒", value: 86400)
    ]

    init(zone: CFZone, api: CloudflareAPI, record: CFDNSRecord?, onSaved: @escaping () -> Void) {
        self.zone = zone
        self.api = api
        self.record = record
        self.onSaved = onSaved

        _type = State(initialValue: record?.type ?? "A")
        _name = State(initialValue: record?.name ?? zone.name)
        _content = State(initialValue: record?.content ?? "")
        _ttl = State(initialValue: record?.ttl ?? 1)
        _priority = State(initialValue: record?.priority.map(String.init) ?? "")
        _proxied = State(initialValue: record?.proxied ?? false)
    }

    private var canProxy: Bool {
        ["A", "AAAA", "CNAME"].contains(type)
    }

    private var needPriority: Bool {
        ["MX", "SRV"].contains(type)
    }

    var body: some View {
        NavigationView {
            Form {
                if record == nil {
                    Section(header: Text("记录类型")) {
                        Picker("类型", selection: $type) {
                            ForEach(types, id: \.self) { item in
                                Text(item).tag(item)
                            }
                        }
                        .onChange(of: type) { _ in
                            if !canProxy { proxied = false }
                        }
                    }
                }

                Section(header: Text("基本信息")) {
                    TextField("名称，如 www.\(zone.name) 或 @", text: $name)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                    TextField("内容", text: $content)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }

                Section(header: Text("TTL")) {
                    Picker("生存时间", selection: $ttl) {
                        ForEach(ttlOptions) { option in
                            Text(option.label).tag(option.value)
                        }
                    }
                }

                if needPriority {
                    Section(
                        header: Text("优先级"),
                        footer: Text("MX / SRV 记录必填，数字越小优先级越高")
                    ) {
                        TextField("如 10", text: $priority)
                            .keyboardType(.numberPad)
                    }
                }

                if canProxy {
                    Section(
                        header: Text("Cloudflare 代理"),
                        footer: Text("开启后流量经过 Cloudflare，可隐藏源站 IP。部分记录类型不支持代理。")
                    ) {
                        Toggle("通过 Cloudflare 代理", isOn: $proxied)
                    }
                }

                if let localError = localError {
                    Section {
                        Text(localError)
                            .font(.footnote)
                            .foregroundColor(.red)
                    }
                }
            }
            .navigationTitle(record == nil ? "新增记录" : "编辑记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await save() }
                    } label: {
                        Text("保存")
                    }
                    .disabled(saving)
                }
            }
        }
    }

    private func save() async {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedContent = content.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedName.isEmpty, !trimmedContent.isEmpty else {
            localError = "名称和内容不能为空"
            return
        }

        var parsedPriority: Int?
        if needPriority {
            guard let value = Int(priority.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                localError = "请输入有效的优先级数字"
                return
            }
            parsedPriority = value
        }

        saving = true
        defer { saving = false }

        let draft = DNSRecordDraft(
            type: type,
            name: trimmedName,
            content: trimmedContent,
            ttl: ttl,
            proxied: canProxy ? proxied : nil,
            priority: parsedPriority
        )

        let snapshot = await api.dnsSnapshot(zoneID: zone.id)
        do {
            if let record = record {
                _ = try await api.updateRecord(zoneID: zone.id, recordID: record.id, draft: draft)
            } else {
                _ = try await api.createRecord(zoneID: zone.id, draft: draft)
            }
            api.recordHistory(
                zoneID: zone.id,
                zoneName: zone.name,
                kind: record == nil ? "dns_create" : "dns_update",
                title: record == nil ? "新增 DNS 记录" : "编辑 DNS 记录",
                detail: "\(zone.name)：\(record == nil ? "新增" : "编辑") \(draft.type) \(draft.name)。变更前快照共 \(snapshot?.count ?? 0) 条。",
                reversible: snapshot != nil,
                snapshot: snapshot
            )
            onSaved()
            dismiss()
        } catch {
            api.recordHistory(
                zoneID: zone.id,
                zoneName: zone.name,
                kind: record == nil ? "dns_create_failed" : "dns_update_failed",
                title: record == nil ? "新增 DNS 记录失败" : "编辑 DNS 记录失败",
                detail: "\(zone.name)：\(draft.type) \(draft.name) 保存失败。",
                reversible: snapshot != nil,
                snapshot: snapshot
            )
            localError = error.localizedDescription
        }
    }
}
