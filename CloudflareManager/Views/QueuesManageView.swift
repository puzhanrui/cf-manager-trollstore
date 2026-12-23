import SwiftUI

@MainActor
final class QueueDetailViewModel: ObservableObject {
    @Published var queue: CFQueueDetail?
    @Published var metrics: CFQueueMetrics?
    @Published var metricsError: String?
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var toast: String?

    let api: CloudflareAPI
    let accountID: String
    let queueID: String
    let queueName: String

    init(api: CloudflareAPI, accountID: String, queueID: String, queueName: String) {
        self.api = api
        self.accountID = accountID
        self.queueID = queueID
        self.queueName = queueName
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            queue = try await api.fetchQueue(accountID: accountID, queueID: queueID)
        } catch {
            errorMessage = error.localizedDescription
        }
        do {
            metrics = try await api.fetchQueueMetrics(
                accountID: accountID,
                queueID: queueID
            )
            metricsError = nil
        } catch {
            metrics = nil
            metricsError = error.localizedDescription
        }
    }

    func setPaused(_ paused: Bool) async {
        await perform(
            kind: paused ? "queue_pause" : "queue_resume",
            title: paused ? "暂停队列投递" : "恢复队列投递",
            detail: "队列 \(queueName)"
        ) {
            self.queue = try await self.api.updateQueue(
                accountID: self.accountID,
                queueID: self.queueID,
                settings: CFQueueSettingsPatch(deliveryPaused: paused)
            )
        }
    }

    func saveSettings(
        deliveryDelay: Int,
        retentionSeconds: Int
    ) async {
        await perform(
            kind: "queue_settings_save",
            title: "保存队列设置",
            detail: "队列 \(queueName) 延迟与保留期"
        ) {
            self.queue = try await self.api.updateQueue(
                accountID: self.accountID,
                queueID: self.queueID,
                settings: CFQueueSettingsPatch(
                    deliveryDelay: deliveryDelay,
                    messageRetentionPeriod: retentionSeconds
                )
            )
        }
    }

    func purge() async {
        await perform(
            kind: "queue_purge",
            title: "清空队列消息",
            detail: "队列 \(queueName) 全部消息永久删除"
        ) {
            try await self.api.purgeQueue(
                accountID: self.accountID,
                queueID: self.queueID
            )
        }
    }

    func addConsumer(
        scriptName: String,
        batchSize: Int,
        maxRetries: Int,
        maxWaitTimeMs: Int,
        deadLetterQueue: String
    ) async {
        var draft = CFQueueConsumerCreate(type: "worker", scriptName: scriptName)
        draft.deadLetterQueue = deadLetterQueue.isEmpty ? nil : deadLetterQueue
        draft.settings = CFQueueConsumerSettingsPatch(
            batchSize: batchSize,
            maxRetries: maxRetries,
            maxWaitTimeMs: maxWaitTimeMs
        )
        await perform(
            kind: "queue_consumer_add",
            title: "添加队列消费者",
            detail: "队列 \(queueName) 添加 Worker \(scriptName)"
        ) {
            _ = try await self.api.addQueueConsumer(
                accountID: self.accountID,
                queueID: self.queueID,
                draft: draft
            )
        }
    }

    func deleteConsumer(_ consumer: CFQueueConsumer) async {
        guard let consumerID = consumer.consumerID else { return }
        await perform(
            kind: "queue_consumer_delete",
            title: "删除队列消费者",
            detail: "队列 \(queueName) 删除消费者 \(consumer.displayName)"
        ) {
            try await self.api.deleteQueueConsumer(
                accountID: self.accountID,
                queueID: self.queueID,
                consumerID: consumerID
            )
        }
    }

    func deleteQueue() async -> Bool {
        let started = Date()
        do {
            try await api.deleteQueue(accountID: accountID, queueID: queueID)
            api.recordHistory(
                kind: "queue_delete",
                title: "删除队列",
                detail: "队列 \(queueName)",
                reversible: false
            )
            RemoteLog.shared.log(
                event: "queue_operation_succeeded",
                durationMs: Int(Date().timeIntervalSince(started) * 1000),
                detail: "queue_delete"
            )
            return true
        } catch {
            errorMessage = error.localizedDescription
            RemoteLog.shared.log(
                event: "queue_operation_failed",
                level: "error",
                durationMs: Int(Date().timeIntervalSince(started) * 1000),
                detail: "queue_delete"
            )
            return false
        }
    }

    private func perform(
        kind: String,
        title: String,
        detail: String,
        operation: () async throws -> Void
    ) async {
        let started = Date()
        do {
            try await operation()
            api.recordHistory(
                kind: kind,
                title: title,
                detail: detail,
                reversible: false
            )
            RemoteLog.shared.log(
                event: "queue_operation_succeeded",
                durationMs: Int(Date().timeIntervalSince(started) * 1000),
                detail: kind
            )
            showToast("已完成")
            await load()
        } catch {
            errorMessage = error.localizedDescription
            RemoteLog.shared.log(
                event: "queue_operation_failed",
                level: "error",
                durationMs: Int(Date().timeIntervalSince(started) * 1000),
                detail: kind
            )
        }
    }

    func showToast(_ message: String) {
        toast = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if toast == message { toast = nil }
        }
    }
}

struct QueueDetailView: View {
    @StateObject private var vm: QueueDetailViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var showPurgeConfirm = false
    @State private var showDeleteQueue = false
    @State private var deleteConfirmText = ""
    @State private var showAddConsumer = false
    @State private var pendingDeleteConsumer: CFQueueConsumer?
    @State private var showSettingsEditor = false

    init(api: CloudflareAPI, accountID: String, queueID: String, queueName: String) {
        _vm = StateObject(wrappedValue: QueueDetailViewModel(
            api: api,
            accountID: accountID,
            queueID: queueID,
            queueName: queueName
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
            Section(header: Text("队列")) {
                infoRow("名称", vm.queueName)
                infoRow("ID", vm.queueID)
                if let settings = vm.queue?.settings {
                    Toggle(
                        "暂停投递",
                        isOn: Binding(
                            get: { settings.deliveryPaused == true },
                            set: { paused in
                                Task { await vm.setPaused(paused) }
                            }
                        )
                    )
                    if let delay = settings.deliveryDelay {
                        infoRow("投递延迟", "\(Int(delay)) 秒")
                    }
                    if let retention = settings.messageRetentionPeriod {
                        infoRow("消息保留", "\(Int(retention)) 秒")
                    }
                }
                Button("编辑延迟与保留期") { showSettingsEditor = true }
            }

            Section(header: Text("积压")) {
                if let metrics = vm.metrics {
                    infoRow("积压消息", "\(Int(metrics.backlogCount ?? 0)) 条")
                    infoRow(
                        "积压大小",
                        R2BucketDetailView.byteText(metrics.backlogBytes ?? 0)
                    )
                    if let oldest = metrics.oldestMessageTimestampMs, oldest > 0 {
                        let date = Date(timeIntervalSince1970: oldest / 1000)
                        infoRow("最早消息", Self.dateText(date))
                    }
                } else if let error = vm.metricsError {
                    Text("积压指标不可用：\(error)")
                        .font(.caption)
                        .foregroundColor(.orange)
                } else {
                    Text("正在读取…").font(.caption).foregroundColor(.secondary)
                }
                Button(role: .destructive) {
                    showPurgeConfirm = true
                } label: {
                    Label("清空全部消息", systemImage: "trash")
                }
            }

            Section(header: Text("消费者（\(vm.queue?.consumers?.count ?? 0)）")) {
                if let consumers = vm.queue?.consumers, !consumers.isEmpty {
                    ForEach(consumers) { consumer in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(consumer.displayName).font(.subheadline)
                                Text("\(consumer.type ?? "—") · \(consumer.settings?.summary ?? "默认设置")")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                if let dead = consumer.deadLetterQueue, !dead.isEmpty {
                                    Text("死信队列：\(dead)")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                            }
                            Spacer()
                            Button(role: .destructive) {
                                pendingDeleteConsumer = consumer
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else if !vm.isLoading {
                    Text("暂无消费者").font(.caption).foregroundColor(.secondary)
                }
                Button {
                    showAddConsumer = true
                } label: {
                    Label("添加 Worker 消费者", systemImage: "plus")
                }
            }

            if let producers = vm.queue?.producers, !producers.isEmpty {
                Section(header: Text("生产者（\(producers.count)）")) {
                    ForEach(producers, id: \.uid) { producer in
                        HStack {
                            Text(producer.displayName)
                            Spacer()
                            Text(producer.type ?? "")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }

            Section {
                Button(role: .destructive) {
                    deleteConfirmText = ""
                    showDeleteQueue = true
                } label: {
                    HStack {
                        Spacer()
                        Label("删除此队列", systemImage: "trash")
                        Spacer()
                    }
                }
            }

            if vm.isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .navigationTitle(vm.queueName)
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
        .confirmationDialog(
            "清空全部消息？",
            isPresented: $showPurgeConfirm,
            titleVisibility: .visible
        ) {
            Button("永久删除全部消息", role: .destructive) {
                Task { await vm.purge() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("队列「\(vm.queueName)」中的全部消息将被永久删除，不可撤销。")
        }
        .alert("删除队列", isPresented: $showDeleteQueue) {
            TextField("输入队列名确认", text: $deleteConfirmText)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                Task {
                    if await vm.deleteQueue() {
                        dismiss()
                    }
                }
            }
            .disabled(deleteConfirmText != vm.queueName)
        } message: {
            Text("将永久删除队列「\(vm.queueName)」及其消息。请输入队列名确认。")
        }
        .confirmationDialog(
            "删除消费者？",
            isPresented: Binding(
                get: { pendingDeleteConsumer != nil },
                set: { if !$0 { pendingDeleteConsumer = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let consumer = pendingDeleteConsumer {
                    Task { await vm.deleteConsumer(consumer) }
                }
                pendingDeleteConsumer = nil
            }
            Button("取消", role: .cancel) { pendingDeleteConsumer = nil }
        } message: {
            Text("删除后该 Worker 将不再消费此队列。")
        }
        .sheet(isPresented: $showAddConsumer) {
            QueueConsumerEditorView { script, batch, retries, wait, dead in
                Task {
                    await vm.addConsumer(
                        scriptName: script,
                        batchSize: batch,
                        maxRetries: retries,
                        maxWaitTimeMs: wait,
                        deadLetterQueue: dead
                    )
                }
            }
        }
        .sheet(isPresented: $showSettingsEditor) {
            QueueSettingsEditorView(
                deliveryDelay: Int(vm.queue?.settings?.deliveryDelay ?? 0),
                retentionSeconds: Int(vm.queue?.settings?.messageRetentionPeriod ?? 86400)
            ) { delay, retention in
                Task {
                    await vm.saveSettings(
                        deliveryDelay: delay,
                        retentionSeconds: retention
                    )
                }
            }
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title).foregroundColor(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing).lineLimit(3)
        }
        .font(.caption)
    }

    private static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_Hans")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }
}

private struct QueueConsumerEditorView: View {
    let onSave: (String, Int, Int, Int, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var scriptName = ""
    @State private var batchSize = "10"
    @State private var maxRetries = "3"
    @State private var maxWaitTimeMs = "5000"
    @State private var deadLetterQueue = ""

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Worker 消费者")) {
                    TextField("Worker 脚本名", text: $scriptName)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                    TextField("批大小", text: $batchSize)
                        .keyboardType(.numberPad)
                    TextField("最大重试", text: $maxRetries)
                        .keyboardType(.numberPad)
                    TextField("最大等待（毫秒）", text: $maxWaitTimeMs)
                        .keyboardType(.numberPad)
                    TextField("死信队列名（可留空）", text: $deadLetterQueue)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }
                Section {
                    Text("Worker 需要实现 queue() 处理函数；脚本不存在或未部署时接口会报错。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("添加消费者")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("添加") {
                        onSave(
                            scriptName.trimmingCharacters(in: .whitespaces),
                            Int(batchSize) ?? 10,
                            Int(maxRetries) ?? 3,
                            Int(maxWaitTimeMs) ?? 5000,
                            deadLetterQueue.trimmingCharacters(in: .whitespaces)
                        )
                        dismiss()
                    }
                    .disabled(scriptName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

private struct QueueSettingsEditorView: View {
    let onSave: (Int, Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var delay: String
    @State private var retention: String

    init(deliveryDelay: Int, retentionSeconds: Int, onSave: @escaping (Int, Int) -> Void) {
        self.onSave = onSave
        _delay = State(initialValue: String(deliveryDelay))
        _retention = State(initialValue: String(retentionSeconds))
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("队列设置")) {
                    TextField("投递延迟（秒）", text: $delay)
                        .keyboardType(.numberPad)
                    TextField("消息保留（秒）", text: $retention)
                        .keyboardType(.numberPad)
                }
                Section {
                    Text("免费版消息保留上限为 86400 秒（24 小时）。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("队列设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        onSave(Int(delay) ?? 0, Int(retention) ?? 86400)
                        dismiss()
                    }
                }
            }
        }
    }
}
