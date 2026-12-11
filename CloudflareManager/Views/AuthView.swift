import SwiftUI

struct AuthView: View {
    @Binding var account: CFAccount
    var isNew: Bool = false
    var hidesCancel: Bool = false
    var onSave: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var localError: String?

    var body: some View {
        NavigationView {
            Form {
                Section {
                    VStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 22)
                                .fill(CFTheme.brand)
                                .frame(width: 78, height: 78)
                                .shadow(color: CFTheme.orange.opacity(0.35), radius: 12, x: 0, y: 6)
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 38, weight: .semibold))
                                .foregroundColor(.white)
                        }
                        Text("CF Manager")
                            .font(.title2.bold())
                        Text("配置 Cloudflare 账号以开始管理域名与 Workers")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                }

                Section(
                    header: Text("账号名称"),
                    footer: Text("用一个容易分辨的名字区分多个 Cloudflare 账号。")
                ) {
                    TextField("如：主账号 / 公司账号", text: $account.name)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                }

                Section(header: Text("认证方式")) {
                    Picker("方式", selection: $account.mode) {
                        Text("API Token").tag(0)
                        Text("Global Key").tag(1)
                    }
                    .pickerStyle(.segmented)
                }

                if account.mode == 0 {
                    Section(
                        header: Text("API Token"),
                        footer: Text("在 Cloudflare 控制台 → 我的个人资料 → API 令牌 中创建。建议只授予：区域读取、DNS 编辑、缓存清除权限。")
                    ) {
                        SecureField("粘贴 API Token", text: $account.token)
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                    }
                } else {
                    Section(
                        header: Text("账户邮箱"),
                        footer: Text("Global API Key 拥有账户全部权限，请妥善保管。")
                    ) {
                        TextField("Cloudflare 账户邮箱", text: $account.email)
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                            .keyboardType(.emailAddress)
                    }
                    Section(header: Text("Global API Key")) {
                        SecureField("粘贴 Global API Key", text: $account.globalKey)
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                    }
                }

                if let localError = localError {
                    Section {
                        Text(localError)
                            .font(.footnote)
                            .foregroundColor(.red)
                    }
                }

                Section {
                    Button(action: save) {
                        Text(isNew ? "添加账号" : "保存")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(CFTheme.orange)
                }
            }
            .tint(CFTheme.orange)
            .navigationTitle(isNew ? "添加账号" : "编辑账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack {
                        if !hidesCancel {
                            Button("取消") { dismiss() }
                        }
                    }
                }
            }
        }
    }

    private func save() {
        let trimmedToken = account.token.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEmail = account.email.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKey = account.globalKey.trimmingCharacters(in: .whitespacesAndNewlines)

        if account.mode == 0 && trimmedToken.isEmpty {
            localError = "请输入 API Token"
            return
        }
        if account.mode == 0 && trimmedToken.count == 32
            && trimmedToken.allSatisfy({ $0.isHexDigit }) {
            localError = "这看起来是 Global API Key（32位）。请切换到 \"Global Key\" 模式，并同时填写账户邮箱。"
            return
        }
        if account.mode == 1 && (trimmedEmail.isEmpty || trimmedKey.isEmpty) {
            localError = "请输入邮箱和 Global API Key"
            return
        }

        account.token = trimmedToken
        account.email = trimmedEmail
        account.globalKey = trimmedKey
        localError = nil
        onSave?()
        dismiss()
    }
}
