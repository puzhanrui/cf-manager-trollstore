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

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "未命名账号" : trimmed
    }

    var credentialSummary: String {
        switch mode {
        case 0:
            let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? "未配置 Token" : "Token \(t.prefix(6))…\(t.suffix(4))"
        default:
            let e = email.trimmingCharacters(in: .whitespacesAndNewlines)
            return e.isEmpty ? "未配置邮箱" : e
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
        switch mode {
        case 0:
            return CloudflareAPI(auth: .token(token))
        default:
            return CloudflareAPI(auth: .globalKey(email: email, key: globalKey))
        }
    }
}

// MARK: - 账号存储

@MainActor
final class AccountStore: ObservableObject {
    @Published var accounts: [CFAccount] = []
    @Published var activeID: String?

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
        save()
    }

    func update(_ account: CFAccount) {
        guard let index = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        accounts[index] = account
        save()
    }

    func delete(_ account: CFAccount) {
        accounts.removeAll { $0.id == account.id }
        if activeID == account.id {
            activeID = accounts.first?.id
        }
        save()
    }

    private func load() {
        let defaults = UserDefaults.standard

        if let data = defaults.data(forKey: accountsKey),
           let decoded = try? JSONDecoder().decode([CFAccount].self, from: data) {
            accounts = decoded
            let saved = defaults.string(forKey: activeIDKey)
            if let saved = saved, decoded.contains(where: { $0.id == saved }) {
                activeID = saved
            } else {
                activeID = decoded.first?.id
            }
            return
        }

        // 迁移旧版单账号凭证（cf_auth_mode / cf_token / cf_email / cf_key）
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
    }

    private func save() {
        if let data = try? JSONEncoder().encode(accounts) {
            UserDefaults.standard.set(data, forKey: accountsKey)
        }
        if let activeID = activeID {
            UserDefaults.standard.set(activeID, forKey: activeIDKey)
        } else {
            UserDefaults.standard.removeObject(forKey: activeIDKey)
        }
    }
}
