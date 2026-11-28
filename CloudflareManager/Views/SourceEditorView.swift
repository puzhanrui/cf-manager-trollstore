import SwiftUI

struct SourceEditorView: View {
    let worker: CFWorkerScript
    let initialSource: String
    @ObservedObject var vm: WorkersViewModel
    let onSaved: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var saving = false
    @State private var localError: String?
    @State private var showConfirm = false

    init(worker: CFWorkerScript, initialSource: String, vm: WorkersViewModel, onSaved: @escaping (String) -> Void) {
        self.worker = worker
        self.initialSource = initialSource
        self.vm = vm
        self.onSaved = onSaved
        _text = State(initialValue: initialSource)
    }

    private var hasChanges: Bool {
        text != initialSource
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                if let localError = localError {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(localError)
                            .font(.caption)
                            .foregroundColor(.red)
                        Button("关闭") { $localError.wrappedValue = nil }
                            .font(.caption)
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .background(Color.red.opacity(0.08))
                }

                TextEditor(text: $text)
                    .font(.system(size: 12, design: .monospaced))
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .padding(.horizontal, 4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(Color.gray.opacity(0.25), lineWidth: 0.5)
                    )
                    .padding(8)

                HStack {
                    Text("\(text.count) 字符")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Spacer()
                    Button {
                        UIPasteboard.general.string = text
                        vm.showToast("源码已复制")
                    } label: {
                        Label("复制", systemImage: "doc.on.doc")
                            .font(.caption)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }
            .navigationTitle("编辑源码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack {
                        Button {
                            showConfirm = true
                        } label: {
                            Text("保存")
                        }
                        .disabled(saving || !hasChanges || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if saving { ProgressView().frame(width: 20) }
                    }
                }
            }
            .alert("确认保存并部署", isPresented: $showConfirm) {
                Button("取消", role: .cancel) {}
                Button("保存部署") {
                    Task { await save() }
                }
            } message: {
                Text("新源码将立即部署到 Cloudflare 脚本「\(worker.displayName)」。现有的环境变量（bindings）和兼容性设置会原样保留。请确认代码无误。")
            }
        }
    }

    private func save() async {
        saving = true
        localError = nil
        defer { saving = false }
        let success = await vm.saveSource(worker: worker, source: text)
        if success {
            onSaved(text)
            dismiss()
        } else {
            localError = vm.errorMessage ?? "保存失败，请查看错误信息"
            vm.errorMessage = nil
        }
    }
}
