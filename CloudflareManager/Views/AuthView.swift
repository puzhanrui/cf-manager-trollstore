import SwiftUI

struct AuthView: View {
    @Binding var mode: Int
    @Binding var token: String
    @Binding var email: String
    @Binding var globalKey: String

    var isSettings: Bool = false

    @Environment(\.dismiss) private var dismiss
    @State private var localError: String?

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("认证方式")) {
                    Picker("方式", selection: $mode) {
                        Text("API Token").tag(0)
                        Text("Global Key").tag(1)
                    }
                    .pickerStyle(.segmented)
                }

                if mode == 0 {
                    Section(
                        header: Text("API Token"),
                        footer: Text("在 Cloudflare 控制台 → 我的个人资料 → API 令牌 中创建。建议只授予：区域读取、DNS 编辑、缓存清除权限。")
                    ) {
                        SecureField("粘贴 API Token", text: $token)
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                    }
                } else {
                    Section(
                        header: Text("账户邮箱"),
                        footer: Text("Global API Key 拥有账户全部权限，请妥善保管。")
                    ) {
                        TextField("Cloudflare 账户邮箱", text: $email)
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                            .keyboardType(.emailAddress)
                    }
                    Section(header: Text("Global API Key")) {
                        SecureField("粘贴 Global API Key", text: $globalKey)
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
                        Text("保存")
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle(isSettings ? "凭证设置" : "Cloudflare 管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack {
                        if isSettings {
                            Button("完成") { dismiss() }
                        }
                    }
                }
            }
        }
    }

    private func save() {
        let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKey = globalKey.trimmingCharacters(in: .whitespacesAndNewlines)

        if mode == 0 && trimmedToken.isEmpty {
            localError = "请输入 API Token"
            return
        }
        if mode == 0 && trimmedToken.count == 32
            && trimmedToken.allSatisfy({ $0.isHexDigit }) {
            localError = "这看起来是 Global API Key（32位）。请切换到 \"Global Key\" 模式，并同时填写账户邮箱。"
            return
        }
        if mode == 1 && (trimmedEmail.isEmpty || trimmedKey.isEmpty) {
            localError = "请输入邮箱和 Global API Key"
            return
        }

        token = trimmedToken
        email = trimmedEmail
        globalKey = trimmedKey
        localError = nil
        dismiss()
    }
}
