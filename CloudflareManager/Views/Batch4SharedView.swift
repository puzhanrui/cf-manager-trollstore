import SwiftUI
import UIKit

enum Batch4Format {
    static func count(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value)) ?? String(Int(value))
    }

    static func bytes(_ value: Double) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(max(0, value)))
    }

    static func datePrefix(_ raw: String?) -> String {
        guard let raw = raw, !raw.isEmpty else { return "未知" }
        return String(raw.prefix(10))
    }

    static func daysUntil(_ raw: String?) -> Int? {
        guard let raw = raw else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var date = formatter.date(from: raw)
        if date == nil {
            formatter.formatOptions = [.withInternetDateTime]
            date = formatter.date(from: raw)
        }
        if date == nil {
            let day = DateFormatter()
            day.calendar = Calendar(identifier: .gregorian)
            day.timeZone = TimeZone(secondsFromGMT: 0)
            day.dateFormat = "yyyy-MM-dd"
            date = day.date(from: String(raw.prefix(10)))
        }
        guard let date = date else { return nil }
        return Calendar.current.dateComponents([.day], from: Date(), to: date).day
    }
}

struct Batch4InfoLine: View {
    let title: String
    let value: String
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(title)
                .foregroundColor(.secondary)
                .frame(width: 92, alignment: .leading)
            Text(value.isEmpty ? "—" : value)
                .multilineTextAlignment(.leading)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .font(.caption)
    }
}

struct Batch4ErrorText: View {
    let message: String
    var body: some View {
        Text(message)
            .font(.caption)
            .foregroundColor(.orange)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// 从「更多」进入 Zone 级功能时先选域名。
struct ZoneFeatureHubView: View {
    let api: CloudflareAPI
    let title: String
    let makeDestination: (CFZone) -> AnyView

    @State private var zones: [CFZone] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var search = ""

    private var filtered: [CFZone] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return zones }
        return zones.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        List {
            if let errorMessage = errorMessage {
                Section { Batch4ErrorText(message: errorMessage) }
            }
            Section(header: Text("选择域名（\(filtered.count)）")) {
                if filtered.isEmpty && !isLoading {
                    Text(zones.isEmpty ? "暂无域名或缺少 Zone:Read 权限" : "无匹配域名")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                ForEach(filtered) { zone in
                    NavigationLink(destination: makeDestination(zone)) {
                        HStack(spacing: 10) {
                            Image(systemName: zone.paused ? "pause.circle" : "globe.americas.fill")
                                .foregroundColor(zone.paused ? .orange : CFTheme.orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(zone.name).font(.subheadline.weight(.medium))
                                Text(zone.paused ? "已暂停" : zone.status)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                        }
                    }
                }
            }
            if isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .tint(CFTheme.orange)
        .searchable(text: $search, prompt: "搜索域名")
        .refreshable { await load() }
        .task { await load() }
    }

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            zones = try await api.fetchZones().sorted { $0.name < $1.name }
            errorMessage = nil
        } catch {
            errorMessage = "域名读取失败：\(error.localizedDescription)"
        }
    }
}

/// 危险操作统一预览确认页。
struct Batch4ConfirmView: View {
    let title: String
    let lines: [String]
    var confirmTitle: String = "确认执行"
    var destructive: Bool = true
    let onConfirm: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                Section(header: Text("影响范围预览")) {
                    if lines.isEmpty {
                        Text("没有需要执行的操作").font(.caption).foregroundColor(.secondary)
                    }
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Section {
                    Button(role: destructive ? .destructive : nil) {
                        onConfirm()
                        dismiss()
                    } label: {
                        HStack {
                            Spacer()
                            Text(confirmTitle)
                            Spacer()
                        }
                    }
                    .disabled(lines.isEmpty)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }
}

/// 只显示一次的密钥（Tunnel token / Turnstile secret）。
struct Batch4SecretView: View {
    let title: String
    let secret: String
    let note: String
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("请立即保存")) {
                    Text(secret)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                    Button {
                        UIPasteboard.general.string = secret
                        copied = true
                    } label: {
                        Label(copied ? "已复制" : "复制", systemImage: "doc.on.doc")
                    }
                }
                Section {
                    Text(note).font(.caption).foregroundColor(.orange)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

struct Batch4JSONEditor: View {
    let title: String
    @Binding var text: String
    var minHeight: CGFloat = 110

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.caption.weight(.semibold))
                Spacer()
                if CFJSONValue.parseJSON(text) != nil {
                    Text("JSON 有效").font(.caption2).foregroundColor(.green)
                } else {
                    Text("JSON 无效").font(.caption2).foregroundColor(.red)
                }
            }
            TextEditor(text: $text)
                .font(.system(.caption, design: .monospaced))
                .frame(minHeight: minHeight)
                .autocapitalization(.none)
                .disableAutocorrection(true)
        }
    }
}


/// 只显示一次的密钥载体（Turnstile secret 等），不落盘、不进日志。
struct RevealedSecret: Identifiable {
    let id = UUID()
    let title: String
    let value: String
    let warning: String
}

struct Batch4SecretRevealView: View {
    let secret: RevealedSecret
    var body: some View {
        Batch4SecretView(title: secret.title, secret: secret.value, note: secret.warning)
    }
}
