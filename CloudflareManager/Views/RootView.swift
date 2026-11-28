import SwiftUI

struct RootView: View {
    @AppStorage("cf_auth_mode") private var authMode = 0
    @AppStorage("cf_token") private var token = ""
    @AppStorage("cf_email") private var email = ""
    @AppStorage("cf_key") private var globalKey = ""

    @State private var showSettings = false

    private var configured: Bool {
        switch authMode {
        case 0:
            return !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        default:
            return !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !globalKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private var api: CloudflareAPI? {
        switch authMode {
        case 0 where !token.isEmpty:
            return CloudflareAPI(auth: .token(token))
        case 1 where !email.isEmpty && !globalKey.isEmpty:
            return CloudflareAPI(auth: .globalKey(email: email, key: globalKey))
        default:
            return nil
        }
    }

    var body: some View {
        Group {
            if let api = api, configured {
                ZoneListView(api: api, showSettings: $showSettings)
                    .id("\(authMode)-\(token)-\(email)-\(globalKey)")
            } else {
                AuthView(
                    mode: $authMode,
                    token: $token,
                    email: $email,
                    globalKey: $globalKey
                )
            }
        }
        .sheet(isPresented: $showSettings) {
            AuthView(
                mode: $authMode,
                token: $token,
                email: $email,
                globalKey: $globalKey,
                isSettings: true
            )
        }
    }
}
