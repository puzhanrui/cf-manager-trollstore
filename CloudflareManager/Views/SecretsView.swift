import SwiftUI

/// Workers 环境变量 / Secrets 管理
struct SecretsView: View {
    @StateObject private var vm: SecretsViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var showEditor = false
    @State private var editName = ""
    @State private var editText = ""
    @State private var editingExisting = false
    @State private var deletingSecret: CFSecret?

    init(api: CloudflareAPI, accountID: String, scriptName: String) {
        _vm = StateObject(wrappedValue: SecretsViewModel(
            api: api, accountID: accountID, scriptName: scriptName
        ))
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
                Section(header: Text("环境变量（\(vm.secrets.count)）"), footer: Text("变量值仅保存时写入，Cloudflare 不会回显。可新增或修改同名变量。")) {
                    if vm.secrets.isEmpty && !vm.isLoading {
                        StatePlaceholder(
                            icon: "key",
                            title: "暂无环境变量",
                            detail: "点击右上角 + 添加",
                            tint: CFTheme.orange
                        )
                    }
                    ForEach(vm.secrets) { secret in
                        HStack(spacing: 10) {
                            Image(systemName: "key.fill")
                                .foregroundColor(CFTheme.orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(secret.name)
                                    .font(.subheadline.weight(.medium))
                                Text(secret.type ?? "secret")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Button {
                                editName = secret.name
                                editText = ""
                                editingExisting = true
                                showEditor = true
                            } label: {
                                Image(systemName: "square.and.pencil")
                                    .font(.caption)
                            }
                            .buttonStyle(.plain)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                deletingSecret = secret
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .navigationTitle("环境变量")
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
            .alert("删除环境变量 / Secret", isPresented: Binding(
                get: { deletingSecret != nil },
                set: { if !$0 { deletingSecret = nil } }
            )) {
                Button("取消", role: .cancel) { deletingSecret = nil }
                Button("删除", role: .destructive) {
                if let secret = deletingSecret {
                    deletingSecret = nil
                    Task { await vm.delete(secret) }
                }
                }
            } message: {
                Text("删除后 Worker 立即读不到这个变量，值不可恢复。确定删除吗？")
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        editName = ""
                        editText = ""
                        editingExisting = false
                        showEditor = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                }
            }
            .sheet(isPresented: $showEditor) {
                SecretEditorView(
                    name: $editName,
                    text: $editText,
                    isExisting: editingExisting
                ) { name, text in
                    await vm.save(name: name, text: text)
                }
            }
        }
    }
}

private struct SecretEditorView: View {
    @Binding var name: String
    @Binding var text: String
    let isExisting: Bool
    let onSave: (String, String) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var saving = false

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("变量名")) {
                    TextField("如 API_KEY", text: $name)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .disabled(isExisting)
                }
                Section(header: Text("变量值"), footer: Text("值不会回显，留空表示保持原值。")) {
                    TextEditor(text: $text)
                        .font(.system(size: 13, design: .monospaced))
                        .frame(minHeight: 100)
                }
            }
            .navigationTitle(isExisting ? "修改变量" : "新增变量")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        Task {
                            saving = true
                            defer { saving = false }
                            if await onSave(name, text) { dismiss() }
                        }
                    }
                    .disabled(saving || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
