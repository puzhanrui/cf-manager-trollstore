import SwiftUI

/// DNS 批量导入 / 导出（BIND 格式）
struct DNSImportView: View {
    let zone: CFZone
    @ObservedObject var vm: DNSRecordViewModel

    @Environment(\.dismiss) private var dismiss
    @State private var mode = 0  // 0 = 导入, 1 = 导出
    @State private var bindText = ""
    @State private var importing = false
    @State private var resultMessage: String?

    private var parsed: DNSParseResult {
        BINDParser.parse(bindText, zoneName: zone.name)
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                Picker("模式", selection: $mode) {
                    Text("导入").tag(0)
                    Text("导出").tag(1)
                }
                .pickerStyle(.segmented)
                .padding()

                if mode == 0 {
                    importView
                } else {
                    exportView
                }
            }
            .navigationTitle("批量导入 / 导出")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
            .alert("导入结果", isPresented: Binding(
                get: { resultMessage != nil },
                set: { if !$0 { resultMessage = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(resultMessage ?? "")
            }
            .alert("操作失败", isPresented: errorBinding) {
                Button("好", role: .cancel) {}
            } message: {
                Text(vm.errorMessage ?? "")
            }
        }
    }

    private var importView: some View {
        VStack(spacing: 12) {
            Text("粘贴 BIND / zone 文件内容，支持 $ORIGIN、$TTL、相对名称与 MX/SRV 优先级。")
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            TextEditor(text: $bindText)
                .font(.system(size: 12, design: .monospaced))
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .frame(minHeight: 220)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(uiColor: .separator).opacity(0.4))
                )

            HStack {
                Text("识别到 \(parsed.drafts.count) 条记录")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(CFTheme.orange)
                Spacer()
                if importing {
                    ProgressView()
                }
            }

            if !parsed.warnings.isEmpty {
                Text("\(parsed.warnings.count) 行被跳过：\(parsed.warnings.prefix(2).joined(separator: "；"))")
                    .font(.caption2)
                    .foregroundColor(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button {
                Task { await runImport() }
            } label: {
                HStack {
                    Spacer()
                    Label("导入 \(parsed.drafts.count) 条记录", systemImage: "square.and.arrow.down")
                    Spacer()
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(CFTheme.orange)
            .disabled(parsed.drafts.isEmpty || importing)

            Spacer()
        }
        .padding(.horizontal)
    }

    private var exportView: some View {
        VStack(spacing: 12) {
            Text("以下是当前域名全部记录的 BIND 格式，可复制备份。")
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            ScrollView {
                Text(BINDExporter.export(records: vm.records, zoneName: zone.name))
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Color(uiColor: .tertiarySystemBackground))
                    .cornerRadius(8)
            }
            .frame(minHeight: 220)

            Button {
                UIPasteboard.general.string = BINDExporter.export(records: vm.records, zoneName: zone.name)
                vm.showToast("已复制到剪贴板")
            } label: {
                HStack {
                    Spacer()
                    Label("复制全部", systemImage: "doc.on.doc")
                    Spacer()
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(CFTheme.orange)

            Spacer()
        }
        .padding(.horizontal)
    }

    private func runImport() async {
        importing = true
        defer { importing = false }
        let summary = await vm.importBIND(bindText, zoneName: zone.name)
        var message = "成功导入 \(summary.succeeded) 条记录"
        if !summary.failures.isEmpty {
            message += "\n失败 \(summary.failures.count) 条：\n" + summary.failures.prefix(3).joined(separator: "\n")
        }
        resultMessage = message
        if summary.succeeded > 0 {
            bindText = ""
        }
    }
}
