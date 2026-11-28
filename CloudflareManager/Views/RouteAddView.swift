import SwiftUI

struct RouteAddView: View {
    @ObservedObject var vm: WorkersViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var zones: [CFZone] = []
    @State private var selectedZoneID = ""
    @State private var pattern = ""
    @State private var script = ""
    @State private var loading = false
    @State private var saving = false
    @State private var localError: String?

    private var selectedZone: CFZone? {
        zones.first { $0.id == selectedZoneID }
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("域名")) {
                    if loading {
                        ProgressView()
                    } else if zones.isEmpty {
                        Text("未找到域名")
                            .foregroundColor(.secondary)
                    } else {
                        Picker("域名", selection: $selectedZoneID) {
                            ForEach(zones) { zone in
                                Text(zone.name).tag(zone.id)
                            }
                        }
                    }
                }

                Section(
                    header: Text("匹配规则"),
                    footer: Text("例子：example.com/* 或 api.example.com/path/*。删除此路由即停用 Worker。")
                ) {
                    TextField("如 www.example.com/*", text: $pattern)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }

                Section(header: Text("脚本名称")) {
                    TextField("从 Worker 列表复制名称", text: $script)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }

                if let localError = localError {
                    Section {
                        Text(localError)
                            .font(.footnote)
                            .foregroundColor(.red)
                    }
                }

                Section {
                    Button {
                        Task { await save() }
                    } label: {
                        HStack {
                            Spacer()
                            if saving { ProgressView() } else { Text("启用路由") }
                            Spacer()
                        }
                    }
                    .disabled(saving || zones.isEmpty)
                }
            }
            .navigationTitle("新增路由")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
            .task {
                loading = true
                defer { loading = false }
                do {
                    zones = try await vm.api.fetchZones()
                    selectedZoneID = zones.first?.id ?? ""
                } catch {
                    localError = error.localizedDescription
                }
            }
        }
    }

    private func save() async {
        let trimmedPattern = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedScript = script.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPattern.isEmpty, !trimmedScript.isEmpty else {
            localError = "请填写匹配规则和脚本名称"
            return
        }
        guard let zone = selectedZone else {
            localError = "请选择域名"
            return
        }

        saving = true
        defer { saving = false }
        await vm.addRoute(
            zoneID: zone.id,
            zoneName: zone.name,
            pattern: trimmedPattern,
            script: trimmedScript
        )
        if vm.errorMessage == nil {
            dismiss()
        } else {
            localError = vm.errorMessage
            vm.errorMessage = nil
        }
    }
}
