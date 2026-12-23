import SwiftUI

struct HistoryView: View {
    let api: CloudflareAPI
    let currentAccountID: String

    @ObservedObject private var store = OperationHistoryStore.shared
    @State private var showClearConfirm = false

    var body: some View {
        List {
            if store.entries.isEmpty {
                Section {
                    StatePlaceholder(
                        icon: "clock.arrow.circlepath",
                        title: "暂无操作历史",
                        detail: "修改或删除 DNS、清缓存、删除 Worker/KV 后，这里会保留最近 100 条记录。",
                        tint: CFTheme.orange
                    )
                }
            }

            ForEach(store.entries) { entry in
                NavigationLink(destination: HistoryDetailView(
                    entry: entry,
                    api: api,
                    currentAccountID: currentAccountID
                )) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            Text(entry.title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Spacer()
                            StatusPill(
                                text: entry.reversible ? "可恢复" : "不可恢复",
                                color: entry.reversible ? .green : .orange
                            )
                        }
                        Text(entry.detail)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                        Text("\(entry.accountName) · \(Self.dateText(entry.createdAt))")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 3)
                }
            }
        }
        .navigationTitle("操作历史")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if !store.entries.isEmpty {
                    Button("清空") { showClearConfirm = true }
                }
            }
        }
        .alert("清空操作历史", isPresented: $showClearConfirm) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) { store.clear() }
        } message: {
            Text("本地快照也会一起删除，之后不能再用这些快照恢复 DNS。")
        }
        .onAppear {
            RemoteLog.shared.log(event: "page_view", count: store.entries.count, detail: "history")
        }
    }

    static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }
}

private struct HistoryDetailView: View {
    let entry: OperationHistoryEntry
    let api: CloudflareAPI
    let currentAccountID: String

    @State private var currentRecords: [CFDNSRecord] = []
    @State private var isLoadingCurrent = false
    @State private var currentError: String?
    @State private var isRestoring = false
    @State private var restoreMessage: String?
    @State private var showSafeConfirm = false
    @State private var showFullConfirm = false

    private var accountMatches: Bool {
        entry.accountID == currentAccountID
    }

    private var plan: DNSRestorePlan? {
        guard let snapshot = entry.snapshot else { return nil }
        return DNSRestorePlanner.plan(snapshot: snapshot, current: currentRecords)
    }

    var body: some View {
        List {
            Section(header: Text("操作")) {
                infoRow("标题", entry.title)
                infoRow("账号", entry.accountName)
                if let zoneName = entry.zoneName {
                    infoRow("域名", zoneName)
                }
                infoRow("时间", HistoryView.dateText(entry.createdAt))
                infoRow("恢复", entry.reversible ? "有 DNS 快照，可恢复" : "不可恢复")
                Text(entry.detail)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            if let snapshot = entry.snapshot {
                Section(header: Text("快照记录（\(snapshot.count)）")) {
                    ForEach(snapshot) { record in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(record.type)  \(record.name)")
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            Text(record.content)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(2)
                            Text("TTL \(record.ttl)\(record.proxied == true ? " · 已代理" : "")")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                }

                Section(header: Text("与当前 DNS 对比")) {
                    if !accountMatches {
                        Text("这条快照属于另一个已保存账号。请先切换到「\(entry.accountName)」再恢复。")
                            .font(.caption)
                            .foregroundColor(.orange)
                    } else if isLoadingCurrent {
                        HStack { ProgressView(); Text("正在读取当前 DNS…").font(.caption) }
                    } else if let currentError = currentError {
                        Text(currentError).font(.caption).foregroundColor(.red)
                        Button("重新读取") { Task { await loadCurrent() } }
                    } else if let plan = plan {
                        infoRow("相同", "\(plan.unchanged) 条")
                        infoRow("安全恢复将补回", "\(plan.creates.count) 条")
                        infoRow("安全恢复将改回", "\(plan.updates.count) 条")
                        infoRow("完整恢复另删多余", "\(plan.deletes.count) 条")

                        ForEach(plan.creates) { record in
                            diffRow(prefix: "补回", record: record.type + " " + record.name, color: .green)
                        }
                        ForEach(Array(plan.updates.enumerated()), id: \.offset) { _, item in
                            diffRow(prefix: "改回", record: item.target.type + " " + item.target.name, color: CFTheme.orange)
                        }
                        ForEach(plan.deletes) { record in
                            diffRow(prefix: "完整恢复删除", record: record.type + " " + record.name, color: .red)
                        }
                    }
                }

                if accountMatches {
                    Section(
                        header: Text("恢复"),
                        footer: Text("安全恢复只补回和改回，不删除快照之后新增的记录。完整恢复会删除当前多余记录。恢复前会自动保存当前 DNS 快照。")
                    ) {
                        Button {
                            showSafeConfirm = true
                        } label: {
                            Label("安全恢复", systemImage: "arrow.uturn.backward.circle")
                        }
                        .disabled(isRestoring || plan == nil || plan?.safeChangeCount == 0)

                        Button(role: .destructive) {
                            showFullConfirm = true
                        } label: {
                            Label("完整恢复（删除多余记录）", systemImage: "exclamationmark.triangle")
                        }
                        .disabled(isRestoring || plan == nil || plan?.fullChangeCount == 0)

                        if isRestoring {
                            HStack { ProgressView(); Text("正在恢复…").font(.caption) }
                        }
                        if let restoreMessage = restoreMessage {
                            Text(restoreMessage)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("历史详情")
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .task { await loadCurrent() }
        .alert("安全恢复 DNS", isPresented: $showSafeConfirm) {
            Button("取消", role: .cancel) {}
            Button("开始恢复") { Task { await restore(full: false) } }
        } message: {
            Text("将补回 \(plan?.creates.count ?? 0) 条、改回 \(plan?.updates.count ?? 0) 条，不删除其他记录。")
        }
        .alert("完整恢复 DNS", isPresented: $showFullConfirm) {
            Button("取消", role: .cancel) {}
            Button("完整恢复", role: .destructive) { Task { await restore(full: true) } }
        } message: {
            Text("除补回和改回外，还会删除当前多余的 \(plan?.deletes.count ?? 0) 条记录。此操作会先保存当前快照。")
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundColor(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing)
        }
        .font(.caption)
    }

    private func diffRow(prefix: String, record: String, color: Color) -> some View {
        HStack(spacing: 8) {
            StatusPill(text: prefix, color: color)
            Text(record).font(.caption).lineLimit(1)
        }
    }

    private func loadCurrent() async {
        guard accountMatches, let zoneID = entry.zoneID, entry.snapshot != nil else { return }
        isLoadingCurrent = true
        currentError = nil
        defer { isLoadingCurrent = false }
        do {
            currentRecords = try await api.fetchRecords(zoneID: zoneID)
        } catch {
            currentError = error.localizedDescription
        }
    }

    private func restore(full: Bool) async {
        guard accountMatches,
              let zoneID = entry.zoneID,
              let snapshot = entry.snapshot,
              let plan = plan else { return }
        isRestoring = true
        restoreMessage = nil
        defer { isRestoring = false }

        let beforeSnapshot = currentRecords.map(DNSRecordSnapshot.init)
        api.recordHistory(
            zoneID: zoneID,
            zoneName: entry.zoneName,
            kind: "dns_restore_before",
            title: "恢复前 DNS 快照",
            detail: "\(entry.zoneName ?? zoneID)：共 \(beforeSnapshot.count) 条，恢复前自动保存。",
            reversible: true,
            snapshot: beforeSnapshot
        )

        var succeeded = 0
        var failures: [String] = []
        for target in plan.creates {
            do {
                _ = try await api.createRecord(zoneID: zoneID, draft: target.draft)
                succeeded += 1
            } catch {
                failures.append("补回 \(target.type) \(target.name)：\(error.localizedDescription)")
            }
        }
        for item in plan.updates {
            do {
                _ = try await api.updateRecord(zoneID: zoneID, recordID: item.current.id, draft: item.target.draft)
                succeeded += 1
            } catch {
                failures.append("改回 \(item.target.type) \(item.target.name)：\(error.localizedDescription)")
            }
        }
        if full {
            for record in plan.deletes {
                do {
                    try await api.deleteRecord(zoneID: zoneID, recordID: record.id)
                    succeeded += 1
                } catch {
                    failures.append("删除 \(record.type) \(record.name)：\(error.localizedDescription)")
                }
            }
        }

        let total = full ? plan.fullChangeCount : plan.safeChangeCount
        restoreMessage = failures.isEmpty
            ? "恢复完成：成功 \(succeeded)/\(total) 项。"
            : "恢复完成：成功 \(succeeded)/\(total) 项，失败 \(failures.count) 项。\n" + failures.joined(separator: "\n")
        api.recordHistory(
            zoneID: zoneID,
            zoneName: entry.zoneName,
            kind: full ? "dns_restore_full" : "dns_restore_safe",
            title: full ? "完整恢复 DNS" : "安全恢复 DNS",
            detail: "\(entry.zoneName ?? zoneID)：成功 \(succeeded)/\(total) 项，失败 \(failures.count) 项。快照共 \(snapshot.count) 条。",
            reversible: true,
            snapshot: beforeSnapshot
        )
        RemoteLog.shared.log(
            event: full ? "dns_restore_full_completed" : "dns_restore_safe_completed",
            level: failures.isEmpty ? "info" : "error",
            count: succeeded,
            detail: "total=\(total) failures=\(failures.count)"
        )
        await loadCurrent()
    }
}
