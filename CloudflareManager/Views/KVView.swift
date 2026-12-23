import SwiftUI

/// Workers KV 命名空间与键值管理
struct KVView: View {
    @StateObject private var vm: KVViewModel
    @Binding var showAccountManager: Bool

    @State private var selectedNamespace: CFKVNamespace?
    @State private var showCreateNamespace = false
    @State private var newNamespaceTitle = ""
    @State private var showAccountPicker = false
    @State private var deletingNamespace: CFKVNamespace?

    init(api: CloudflareAPI, showAccountManager: Binding<Bool>) {
        _vm = StateObject(wrappedValue: KVViewModel(api: api))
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
            ZStack {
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

                    Section(header: Text("命名空间（\(vm.namespaces.count)）")) {
                        if vm.namespaces.isEmpty && !vm.isLoading {
                            StatePlaceholder(
                                icon: "tray",
                                title: "暂无 KV 命名空间",
                                detail: "点击右上角 + 创建",
                                tint: CFTheme.orange
                            )
                        }
                        ForEach(vm.namespaces) { ns in
                            NavigationLink(destination: KVKeysView(vm: vm, namespace: ns)) {
                                HStack(spacing: 12) {
                                    BrandBadge(icon: "tray.full.fill", side: 38)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(ns.title)
                                            .font(.subheadline.weight(.medium))
                                        Text(ns.id)
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .padding(.vertical, 3)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    deletingNamespace = ns
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
                if vm.isLoading && vm.namespaces.isEmpty { ProgressView() }
            }
            .navigationTitle("KV 存储")
            .tint(CFTheme.orange)
            .task { await vm.load() }
            .refreshable { await vm.load() }
            .cfToast(vm.toast)
            .alert("操作失败", isPresented: errorBinding) {
                Button("好", role: .cancel) {}
            } message: {
                Text(vm.errorMessage ?? "")
            }
            .alert("删除 KV 命名空间", isPresented: Binding(
                get: { deletingNamespace != nil },
                set: { if !$0 { deletingNamespace = nil } }
            )) {
                Button("取消", role: .cancel) { deletingNamespace = nil }
                Button("删除", role: .destructive) {
                if let namespace = deletingNamespace {
                    deletingNamespace = nil
                    Task { await vm.deleteNamespace(namespace) }
                }
                }
            } message: {
                Text("整个命名空间及其全部键值会被永久删除，不可恢复。确定删除吗？")
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { showAccountManager = true } label: {
                        Image(systemName: "person.crop.circle")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        newNamespaceTitle = ""
                        showCreateNamespace = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                }
            }
            .alert("新建命名空间", isPresented: $showCreateNamespace) {
                TextField("名称", text: $newNamespaceTitle)
                Button("取消", role: .cancel) {}
                Button("创建") {
                    Task { await vm.createNamespace(newNamespaceTitle) }
                }
            } message: {
                Text("输入一个便于识别的名称")
            }
            .sheet(isPresented: $showAccountPicker) {
                KVAccountPickerView(vm: vm)
            }
        }
    }
}

private struct KVAccountPickerView: View {
    @ObservedObject var vm: KVViewModel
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

/// 单个命名空间下的键列表
private struct KVKeysView: View {
    @ObservedObject var vm: KVViewModel
    let namespace: CFKVNamespace

    @State private var showEditor = false
    @State private var keyName = ""
    @State private var keyValue = ""
    @State private var search = ""
    @State private var deletingKey: CFKVKey?

    private var filtered: [CFKVKey] {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return vm.keys }
        return vm.keys.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        List {
            Section(header: Text("键（\(vm.keys.count)）")) {
                ForEach(filtered) { key in
                    HStack(spacing: 10) {
                        Image(systemName: "key")
                            .foregroundColor(CFTheme.orange)
                        Text(key.name)
                            .font(.subheadline)
                            .lineLimit(1)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        keyName = key.name
                        keyValue = ""
                        showEditor = true
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            deletingKey = key
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
            if vm.nextKeysCursor != nil {
                Section {
                    Button {
                        Task { await vm.loadMoreKeys(namespaceID: namespace.id) }
                    } label: {
                        if vm.isLoadingKeys {
                            HStack { ProgressView(); Text("正在加载…") }
                        } else {
                            Label("加载更多键", systemImage: "arrow.down.circle")
                        }
                    }
                    .disabled(vm.isLoadingKeys)
                }
            }
        }
        .navigationTitle(namespace.title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "搜索键名")
        .task { await vm.loadKeys(namespaceID: namespace.id) }
        .refreshable { await vm.loadKeys(namespaceID: namespace.id) }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    keyName = ""
                    keyValue = ""
                    showEditor = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                }
            }
        }
        .alert("删除 KV 键", isPresented: Binding(
            get: { deletingKey != nil },
            set: { if !$0 { deletingKey = nil } }
        )) {
            Button("取消", role: .cancel) { deletingKey = nil }
            Button("删除", role: .destructive) {
                if let key = deletingKey {
                    deletingKey = nil
                    Task { await vm.deleteValue(namespaceID: namespace.id, key: key.name) }
                }
            }
        } message: {
            Text("这个键及其值会被永久删除，历史中不保存值。确定删除吗？")
        }
        .sheet(isPresented: $showEditor) {
            KVValueEditorView(
                keyName: $keyName,
                keyValue: $keyValue,
                namespaceID: namespace.id,
                vm: vm
            )
        }
    }
}

private struct KVValueEditorView: View {
    @Binding var keyName: String
    @Binding var keyValue: String
    let namespaceID: String
    @ObservedObject var vm: KVViewModel

    @Environment(\.dismiss) private var dismiss
    @State private var saving = false

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("键名")) {
                    TextField("如 config:home", text: $keyName)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }
                Section(header: Text("值")) {
                    TextEditor(text: $keyValue)
                        .font(.system(size: 13, design: .monospaced))
                        .frame(minHeight: 160)
                }
            }
            .navigationTitle("写入键值")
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
                            if await vm.putValue(namespaceID: namespaceID, key: keyName, value: keyValue) {
                                dismiss()
                            }
                        }
                    }
                    .disabled(saving || keyName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
