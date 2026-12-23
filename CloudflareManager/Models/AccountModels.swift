import Foundation

// MARK: - 账号模型

struct CFAccount: Codable, Identifiable, Hashable {
    let id: String
    var name: String
    var mode: Int          // 0 = API Token, 1 = Global Key
    var token: String
    var email: String
    var globalKey: String

    init(
        id: String = UUID().uuidString,
        name: String,
        mode: Int,
        token: String = "",
        email: String = "",
        globalKey: String = ""
    ) {
        self.id = id
        self.name = name
        self.mode = mode
        self.token = token
        self.email = email
        self.globalKey = globalKey
    }

    enum CodingKeys: String, CodingKey {
        case id, name, mode, token, email, globalKey
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        mode = try container.decodeIfPresent(Int.self, forKey: .mode) ?? 0
        token = try container.decodeIfPresent(String.self, forKey: .token) ?? ""
        email = try container.decodeIfPresent(String.self, forKey: .email) ?? ""
        globalKey = try container.decodeIfPresent(String.self, forKey: .globalKey) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(mode, forKey: .mode)
        try container.encode(token, forKey: .token)
        try container.encode(email, forKey: .email)
        try container.encode(globalKey, forKey: .globalKey)
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "未命名账号" : trimmed
    }

    var credentialSummary: String {
        switch mode {
        case 0:
            return token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "未配置 Token"
                : "API Token 已保存（钥匙串）"
        default:
            let e = email.trimmingCharacters(in: .whitespacesAndNewlines)
            return e.isEmpty ? "未配置邮箱" : "\(e) · Global Key 已保存（钥匙串）"
        }
    }

    var isConfigured: Bool {
        switch mode {
        case 0:
            return !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        default:
            return !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !globalKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var api: CloudflareAPI? {
        guard isConfigured else { return nil }
        let api: CloudflareAPI
        switch mode {
        case 0:
            api = CloudflareAPI(auth: .token(token))
        default:
            api = CloudflareAPI(auth: .globalKey(email: email, key: globalKey))
        }
        api.contextAccountID = id
        api.contextAccountName = displayName
        return api
    }
}

private struct CFAccountMetadata: Codable {
    let id: String
    let name: String
    let mode: Int
    let email: String

    init(account: CFAccount) {
        id = account.id
        name = account.name
        mode = account.mode
        email = account.email
    }
}

// MARK: - 账号存储

@MainActor
final class AccountStore: ObservableObject {
    @Published var accounts: [CFAccount] = []
    @Published var activeID: String?
    @Published private(set) var credentialRevision = 0
    @Published private(set) var storageWarning: String?

    private let accountsKey = "cf_accounts_v2"
    private let activeIDKey = "cf_active_account_v2"

    init() {
        load()
    }

    var activeAccount: CFAccount? {
        accounts.first { $0.id == activeID }
    }

    func select(_ account: CFAccount) {
        activeID = account.id
        save()
    }

    func add(_ account: CFAccount) {
        accounts.append(account)
        activeID = account.id
        credentialRevision += 1
        save()
    }

    func update(_ account: CFAccount) {
        guard let index = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        accounts[index] = account
        credentialRevision += 1
        save()
    }

    func delete(_ account: CFAccount) {
        accounts.removeAll { $0.id == account.id }
        KeychainStore.delete(account: KeychainStore.tokenKey(accountID: account.id))
        KeychainStore.delete(account: KeychainStore.globalKeyKey(accountID: account.id))
        if activeID == account.id {
            activeID = accounts.first?.id
        }
        credentialRevision += 1
        save()
    }

    private func load() {
        let defaults = UserDefaults.standard

        if let data = defaults.data(forKey: accountsKey),
           let decoded = try? JSONDecoder().decode([CFAccount].self, from: data) {
            var loaded = decoded
            var hadPlaintextSecret = false
            var keychainFailed = false
            var missingKeychainSecret = false

            for index in loaded.indices {
                let account = loaded[index]
                if !account.token.isEmpty || !account.globalKey.isEmpty {
                    hadPlaintextSecret = true
                    let tokenOK = KeychainStore.saveAndVerify(
                        account.token,
                        account: KeychainStore.tokenKey(accountID: account.id)
                    )
                    let keyOK = KeychainStore.saveAndVerify(
                        account.globalKey,
                        account: KeychainStore.globalKeyKey(accountID: account.id)
                    )
                    if !tokenOK || !keyOK { keychainFailed = true }
                } else {
                    loaded[index].token = KeychainStore.read(
                        account: KeychainStore.tokenKey(accountID: account.id)
                    ) ?? ""
                    loaded[index].globalKey = KeychainStore.read(
                        account: KeychainStore.globalKeyKey(accountID: account.id)
                    ) ?? ""
                    if loaded[index].mode == 0 && loaded[index].token.isEmpty {
                        missingKeychainSecret = true
                    }
                    if loaded[index].mode == 1 && loaded[index].globalKey.isEmpty {
                        missingKeychainSecret = true
                    }
                }
            }

            accounts = loaded
            let saved = defaults.string(forKey: activeIDKey)
            if let saved = saved, loaded.contains(where: { $0.id == saved }) {
                activeID = saved
            } else {
                activeID = loaded.first?.id
            }

            if keychainFailed {
                storageWarning = "钥匙串写入失败，旧凭证暂时保留在原位置以防丢失。请不要删除 App，并把此提示截图发给 Muse。"
                RemoteLog.shared.log(event: "keychain_migration_failed", level: "error", count: loaded.count)
            } else {
                if hadPlaintextSecret {
                    save()
                    RemoteLog.shared.log(event: "keychain_migration_completed", count: loaded.count)
                }
                if missingKeychainSecret {
                    storageWarning = "有账号的钥匙串凭证读取不到，请在账号管理里重新编辑并保存该账号。"
                    RemoteLog.shared.log(event: "keychain_secret_missing", level: "error", count: loaded.count)
                }
            }
            return
        }

        // 迁移更旧版单账号凭证（cf_auth_mode / cf_token / cf_email / cf_key）
        let mode = defaults.integer(forKey: "cf_auth_mode")
        let token = defaults.string(forKey: "cf_token") ?? ""
        let email = defaults.string(forKey: "cf_email") ?? ""
        let key = defaults.string(forKey: "cf_key") ?? ""
        guard !token.isEmpty || (!email.isEmpty && !key.isEmpty) else { return }

        let legacy = CFAccount(
            name: "默认账号",
            mode: mode,
            token: token,
            email: email,
            globalKey: key
        )
        accounts = [legacy]
        activeID = legacy.id
        save()
        if storageWarning == nil {
            defaults.removeObject(forKey: "cf_auth_mode")
            defaults.removeObject(forKey: "cf_token")
            defaults.removeObject(forKey: "cf_email")
            defaults.removeObject(forKey: "cf_key")
        }
    }

    private func save() {
        var keychainOK = true
        for account in accounts {
            let tokenOK = KeychainStore.saveAndVerify(
                account.token,
                account: KeychainStore.tokenKey(accountID: account.id)
            )
            let keyOK = KeychainStore.saveAndVerify(
                account.globalKey,
                account: KeychainStore.globalKeyKey(accountID: account.id)
            )
            if !tokenOK || !keyOK { keychainOK = false }
        }

        if keychainOK {
            storageWarning = nil
            let metadata = accounts.map(CFAccountMetadata.init)
            if let data = try? JSONEncoder().encode(metadata) {
                UserDefaults.standard.set(data, forKey: accountsKey)
            }
            UserDefaults.standard.removeObject(forKey: "cf_auth_mode")
            UserDefaults.standard.removeObject(forKey: "cf_token")
            UserDefaults.standard.removeObject(forKey: "cf_email")
            UserDefaults.standard.removeObject(forKey: "cf_key")
        } else {
            // 钥匙串不可用时保留旧格式，避免覆盖安装后凭证丢失；界面会明确提示。
            storageWarning = "钥匙串写入失败，凭证暂时保留在原位置以防丢失。请不要删除 App，并把此提示截图发给 Muse。"
            if let data = try? JSONEncoder().encode(accounts) {
                UserDefaults.standard.set(data, forKey: accountsKey)
            }
            RemoteLog.shared.log(event: "keychain_save_failed", level: "error", count: accounts.count)
        }

        if let activeID = activeID {
            UserDefaults.standard.set(activeID, forKey: activeIDKey)
        } else {
            UserDefaults.standard.removeObject(forKey: activeIDKey)
        }
    }
}
