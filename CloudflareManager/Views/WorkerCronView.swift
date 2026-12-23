import SwiftUI

/// Workers 脚本的 Cron 定时触发管理
struct WorkerCronView: View {
    @StateObject private var vm: WorkerCronViewModel

    @State private var showAdd = false
    @State private var newCron = ""
    @State private var deletingCron: String?

    init(api: CloudflareAPI, accountID: String, scriptName: String) {
        _vm = StateObject(wrappedValue: WorkerCronViewModel(
            api: api,
            accountID: accountID,
            scriptName: scriptName
        ))
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )
    }

    var body: some View {
        List {
            Section(header: Text("定时触发（\(vm.crons.count)）"),
                    footer: Text("使用 5 段式 Cron 表达式（UTC 时间），例如 */5 * * * * 表示每 5 分钟触发一次。")) {
                if vm.crons.isEmpty && !vm.isLoading {
                    Text("暂无定时触发").font(.caption).foregroundColor(.secondary)
                }
                ForEach(vm.crons, id: \.self) { cron in
                    HStack(spacing: 10) {
                        Image(systemName: "clock.fill").foregroundColor(CFTheme.orange)
                        Text(cron)
                            .font(.system(size: 13, design: .monospaced))
                        Spacer()
                    }
                    .padding(.vertical, 2)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            deletingCron = cron
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
                Button {
                    newCron = ""
                    showAdd = true
                } label: {
                    Label("添加 Cron 定时", systemImage: "plus.circle")
                }
            }
        }
        .navigationTitle("Cron 定时触发")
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
        .alert("删除 Cron 定时触发", isPresented: Binding(
            get: { deletingCron != nil },
            set: { if !$0 { deletingCron = nil } }
        )) {
            Button("取消", role: .cancel) { deletingCron = nil }
            Button("删除", role: .destructive) {
                if let cron = deletingCron {
                    deletingCron = nil
                    Task { await vm.remove(cron) }
                }
            }
        } message: {
            Text("删除后 Worker 不再按这个表达式定时运行。确定删除吗？")
        }
        .alert("添加 Cron 表达式", isPresented: $showAdd) {
            TextField("*/5 * * * *", text: $newCron)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
            Button("取消", role: .cancel) {}
            Button("添加") {
                Task { await vm.add(newCron) }
            }
        } message: {
            Text("输入 5 段式 Cron 表达式（分 时 日 月 周）")
        }
    }
}
