import AuthenticationServices
import CryptoKit
import Foundation
import Security
import UIKit

enum OAuthProvider: String, CaseIterable, Identifiable {
    case google
    case discord

    var id: String { rawValue }

    var title: String {
        switch self {
        case .google: return "Google"
        case .discord: return "Discord"
        }
    }
}

struct SupabaseUser: Codable, Equatable {
    let id: String
    let email: String?
    let provider: String?
    let displayName: String?
    let avatarURL: String?

    var bestLabel: String {
        if let name = displayName, !name.isEmpty { return name }
        if let email, !email.isEmpty { return email }
        return "Аккаунт Ledger"
    }

    var avatarInitial: String {
        let source = (displayName?.isEmpty == false ? displayName : email) ?? "Я"
        guard let ch = source.trimmingCharacters(in: .whitespacesAndNewlines).first else { return "Я" }
        return String(ch).uppercased()
    }
}

struct SupabaseSession: Codable, Equatable {
    let accessToken: String
    let refreshToken: String
    let expiresAt: Date
    let user: SupabaseUser
}

enum SignUpOutcome {
    case signedIn(SupabaseSession)
    case confirmationRequired(email: String)
}

enum SupabaseServiceError: LocalizedError {
    case message(String)
    case providerDisabled(OAuthProvider)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .message(let text):
            return text
        case .providerDisabled(let provider):
            return "Вход через \(provider.title) ещё не включён в Supabase Dashboard → Authentication → Providers (сейчас работает вход по почте)."
        case .cancelled:
            return "Вход отменён"
        }
    }
}

final class KeychainSessionStore {
    private let service = "com.ledger.personal.supabase"
    private let account = "session"

    func load() -> SupabaseSession? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(SupabaseSession.self, from: data)
    }

    func save(_ session: SupabaseSession) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        delete()
        let attrs: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        SecItemAdd(attrs as CFDictionary, nil)
    }

    func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

@MainActor
final class SupabaseAuthService: NSObject, ASWebAuthenticationPresentationContextProviding {
    private let keychain = KeychainSessionStore()
    private var activeWebAuthSession: ASWebAuthenticationSession?

    func loadSavedSession() -> SupabaseSession? {
        keychain.load()
    }

    func saveSession(_ session: SupabaseSession) {
        keychain.save(session)
    }

    func clearSession() {
        keychain.delete()
    }

    // MARK: - ASWebAuthenticationPresentationContextProviding

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        return windows.first(where: \.isKeyWindow) ?? windows.first ?? ASPresentationAnchor()
    }

    // MARK: - Token Refresh

    func validSession(for session: SupabaseSession) async throws -> SupabaseSession {
        if session.expiresAt.timeIntervalSinceNow > 60 {
            return session
        }
        let refreshed = try await refreshToken(session.refreshToken)
        keychain.save(refreshed)
        return refreshed
    }

    private func refreshToken(_ refreshToken: String) async throws -> SupabaseSession {
        let url = SupabaseConfig.projectURL.appendingPathComponent("/auth/v1/token")
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "grant_type", value: "refresh_token")]

        let body = try JSONSerialization.data(withJSONObject: ["refresh_token": refreshToken])
        let (data, _) = try await performAuthRequest(url: components.url!, method: "POST", body: body)
        return try parseSessionResponse(data)
    }

    // MARK: - Email Auth

    func signInWithEmail(email: String, password: String) async throws -> SupabaseSession {
        let url = SupabaseConfig.projectURL.appendingPathComponent("/auth/v1/token")
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "grant_type", value: "password")]

        let payload: [String: Any] = [
            "email": email.trimmingCharacters(in: .whitespacesAndNewlines),
            "password": password
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, _) = try await performAuthRequest(url: components.url!, method: "POST", body: body)
        let session = try parseSessionResponse(data)
        keychain.save(session)
        return session
    }

    func signUpWithEmail(email: String, password: String) async throws -> SignUpOutcome {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = SupabaseConfig.projectURL.appendingPathComponent("/auth/v1/signup")
        let payload: [String: Any] = [
            "email": cleanEmail,
            "password": password
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, _) = try await performAuthRequest(url: url, method: "POST", body: body)

        if let session = try? parseSessionResponse(data) {
            keychain.save(session)
            return .signedIn(session)
        }
        return .confirmationRequired(email: cleanEmail)
    }

    // MARK: - OAuth (Google / Discord via ASWebAuthenticationSession + PKCE)

    func isProviderEnabled(_ provider: OAuthProvider) async -> Bool? {
        let url = SupabaseConfig.projectURL.appendingPathComponent("/auth/v1/settings")
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue(SupabaseConfig.publishableKey, forHTTPHeaderField: "apikey")
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let external = json["external"] as? [String: Any] else {
                return nil
            }
            return external[provider.rawValue] as? Bool
        } catch {
            return nil
        }
    }

    func signInWithOAuth(provider: OAuthProvider) async throws -> SupabaseSession {
        if await isProviderEnabled(provider) == false {
            throw SupabaseServiceError.providerDisabled(provider)
        }

        let codeVerifier = Self.generateCodeVerifier()
        let codeChallenge = Self.codeChallenge(for: codeVerifier)

        var components = URLComponents(url: SupabaseConfig.projectURL.appendingPathComponent("/auth/v1/authorize"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "provider", value: provider.rawValue),
            URLQueryItem(name: "redirect_to", value: SupabaseConfig.redirectURL),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "s256")
        ]

        let callbackURL = try await startWebAuth(url: components.url!)
        let session = try await handleOAuthCallback(callbackURL, codeVerifier: codeVerifier, fallbackProvider: provider.rawValue)
        keychain.save(session)
        return session
    }

    private func startWebAuth(url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let webSession = ASWebAuthenticationSession(
                url: url,
                callbackURLScheme: SupabaseConfig.callbackScheme
            ) { [weak self] callbackURL, error in
                Task { @MainActor in
                    self?.activeWebAuthSession = nil
                    if let callbackURL {
                        continuation.resume(returning: callbackURL)
                        return
                    }
                    if let asErr = error as? ASWebAuthenticationSessionError, asErr.code == .canceledLogin {
                        continuation.resume(throwing: SupabaseServiceError.cancelled)
                        return
                    }
                    continuation.resume(throwing: SupabaseServiceError.message(error?.localizedDescription ?? "Не удалось завершить вход"))
                }
            }
            webSession.presentationContextProvider = self
            webSession.prefersEphemeralWebBrowserSession = false
            self.activeWebAuthSession = webSession
            if !webSession.start() {
                self.activeWebAuthSession = nil
                continuation.resume(throwing: SupabaseServiceError.message("Не удалось открыть окно авторизации"))
            }
        }
    }

    private func handleOAuthCallback(_ callbackURL: URL, codeVerifier: String, fallbackProvider: String) async throws -> SupabaseSession {
        let components = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)
        var params: [String: String] = [:]
        components?.queryItems?.forEach { item in
            if let val = item.value { params[item.name] = val }
        }
        if let fragment = components?.fragment, !fragment.isEmpty {
            let fragComp = URLComponents(string: "https://dummy.local?\(fragment)")
            fragComp?.queryItems?.forEach { item in
                if let val = item.value { params[item.name] = val }
            }
        }

        if let errorDesc = params["error_description"] ?? params["error"] {
            throw SupabaseServiceError.message(errorDesc.removingPercentEncoding ?? errorDesc)
        }

        if let code = params["code"], !code.isEmpty {
            let url = SupabaseConfig.projectURL.appendingPathComponent("/auth/v1/token")
            var tokenComp = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            tokenComp.queryItems = [URLQueryItem(name: "grant_type", value: "pkce")]
            let body = try JSONSerialization.data(withJSONObject: [
                "auth_code": code,
                "code_verifier": codeVerifier
            ])
            let (data, _) = try await performAuthRequest(url: tokenComp.url!, method: "POST", body: body)
            return try parseSessionResponse(data, fallbackProvider: fallbackProvider)
        }

        if let accessToken = params["access_token"], let refreshToken = params["refresh_token"] {
            let expiresIn = Double(params["expires_in"] ?? "") ?? 3600
            let user = try await fetchUser(accessToken: accessToken, fallbackProvider: fallbackProvider)
            return SupabaseSession(
                accessToken: accessToken,
                refreshToken: refreshToken,
                expiresAt: Date().addingTimeInterval(expiresIn),
                user: user
            )
        }

        throw SupabaseServiceError.message("Сервер не вернул токен авторизации")
    }

    private func fetchUser(accessToken: String, fallbackProvider: String) async throws -> SupabaseUser {
        let url = SupabaseConfig.projectURL.appendingPathComponent("/auth/v1/user")
        var req = URLRequest(url: url, timeoutInterval: 12)
        req.setValue(SupabaseConfig.publishableKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SupabaseServiceError.message("Не удалось получить профиль пользователя")
        }
        return parseUserObject(json, fallbackProvider: fallbackProvider)
    }

    func signOut(session: SupabaseSession?) async {
        defer { keychain.delete() }
        guard let session else { return }
        let url = SupabaseConfig.projectURL.appendingPathComponent("/auth/v1/logout")
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.httpMethod = "POST"
        req.setValue(SupabaseConfig.publishableKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        _ = try? await URLSession.shared.data(for: req)
    }

    // MARK: - Cloud Snapshot REST Sync

    func fetchSnapshot(session: SupabaseSession) async throws -> (snapshot: LedgerDataSnapshot, updatedAt: Date)? {
        let fresh = try await validSession(for: session)
        let base = SupabaseConfig.projectURL.appendingPathComponent("/rest/v1/ledger_snapshots")
        var comp = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        comp.queryItems = [
            URLQueryItem(name: "user_id", value: "eq.\(fresh.user.id)"),
            URLQueryItem(name: "select", value: "payload,updated_at"),
            URLQueryItem(name: "limit", value: "1")
        ]

        var req = URLRequest(url: comp.url!, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 15)
        req.setValue(SupabaseConfig.publishableKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(fresh.accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw SupabaseServiceError.message("Нет ответа от сервера")
        }
        guard (200...299).contains(http.statusCode) else {
            throw SupabaseServiceError.message(Self.extractErrorMessage(from: data) ?? "Ошибка загрузки данных (\(http.statusCode))")
        }

        let decoder = JSONDecoder()
        let rows = try decoder.decode([RemoteSnapshotRow].self, from: data)
        guard let row = rows.first else { return nil }
        let remoteDate = Self.parseISO8601(row.updatedAt) ?? row.payload.updatedAt
        return (row.payload, remoteDate)
    }

    func upsertSnapshot(_ snapshot: LedgerDataSnapshot, updatedAt: Date, session: SupabaseSession) async throws {
        let fresh = try await validSession(for: session)
        let url = SupabaseConfig.projectURL.appendingPathComponent("/rest/v1/ledger_snapshots")

        let bodyObj = RemoteUpsertBody(
            userId: fresh.user.id,
            payload: snapshot,
            updatedAt: Self.iso8601String(from: updatedAt)
        )
        let bodyData = try JSONEncoder().encode(bodyObj)

        var req = URLRequest(url: url, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.httpBody = bodyData
        req.setValue(SupabaseConfig.publishableKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(fresh.accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            throw SupabaseServiceError.message(Self.extractErrorMessage(from: data) ?? "Ошибка синхронизации (\(code))")
        }
    }

    // MARK: - HTTP & Parsing Helpers

    private func performAuthRequest(url: URL, method: String, body: Data?) async throws -> (Data, HTTPURLResponse) {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 15)
        req.httpMethod = method
        req.httpBody = body
        req.setValue(SupabaseConfig.publishableKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw SupabaseServiceError.message("Ошибка сети")
        }
        guard (200...299).contains(http.statusCode) else {
            throw SupabaseServiceError.message(Self.extractErrorMessage(from: data) ?? "Ошибка авторизации (\(http.statusCode))")
        }
        return (data, http)
    }

    private func parseSessionResponse(_ data: Data, fallbackProvider: String = "email") throws -> SupabaseSession {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accessToken = json["access_token"] as? String,
              let refreshToken = json["refresh_token"] as? String,
              let userDict = json["user"] as? [String: Any] else {
            throw SupabaseServiceError.message("Неверный ответ сервера авторизации")
        }
        let expiresIn = (json["expires_in"] as? Double) ?? Double(json["expires_in"] as? Int ?? 3600)
        let user = parseUserObject(userDict, fallbackProvider: fallbackProvider)
        return SupabaseSession(
            accessToken: accessToken,
            refreshToken: refreshToken,
            expiresAt: Date().addingTimeInterval(expiresIn),
            user: user
        )
    }

    private func parseUserObject(_ dict: [String: Any], fallbackProvider: String) -> SupabaseUser {
        let id = (dict["id"] as? String) ?? ""
        let email = dict["email"] as? String
        let appMeta = dict["app_metadata"] as? [String: Any]
        let userMeta = dict["user_metadata"] as? [String: Any]
        let provider = (appMeta?["provider"] as? String) ?? fallbackProvider
        let displayName = (userMeta?["full_name"] as? String)
            ?? (userMeta?["name"] as? String)
            ?? (userMeta?["global_name"] as? String)
            ?? (userMeta?["preferred_username"] as? String)
        let avatarURL = (userMeta?["avatar_url"] as? String)
            ?? (userMeta?["picture"] as? String)
        return SupabaseUser(id: id, email: email, provider: provider, displayName: displayName, avatarURL: avatarURL)
    }

    private static func extractErrorMessage(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let raw = (json["error_description"] as? String)
            ?? (json["msg"] as? String)
            ?? (json["message"] as? String)
            ?? (json["error"] as? String)
        guard let raw, !raw.isEmpty else { return nil }
        let lower = raw.lowercased()
        if lower.contains("invalid login credentials") { return "Неверная почта или пароль" }
        if lower.contains("email not confirmed") { return "Подтверди почту по ссылке из письма" }
        if lower.contains("user already registered") { return "Этот email уже зарегистрирован" }
        if lower.contains("password should be at least") { return "Пароль должен быть не короче 6 символов" }
        return raw
    }

    private static func generateCodeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 48)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return base64URLEncode(Data(bytes))
    }

    private static func codeChallenge(for verifier: String) -> String {
        let hash = SHA256.hash(data: Data(verifier.utf8))
        return base64URLEncode(Data(hash))
    }

    private static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func iso8601String(from date: Date) -> String {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fmt.string(from: date)
    }

    private static func parseISO8601(_ str: String) -> Date? {
        let f1 = ISO8601DateFormatter()
        f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f1.date(from: str) { return d }
        let f2 = ISO8601DateFormatter()
        f2.formatOptions = [.withInternetDateTime]
        return f2.date(from: str)
    }
}

private struct RemoteSnapshotRow: Decodable {
    let payload: LedgerDataSnapshot
    let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case payload
        case updatedAt = "updated_at"
    }
}

private struct RemoteUpsertBody: Encodable {
    let userId: String
    let payload: LedgerDataSnapshot
    let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case payload
        case updatedAt = "updated_at"
    }
}
