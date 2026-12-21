import Foundation
import Security

enum AccountState: Equatable {
    case signedOut
    // The sign-in ran out; the records stay on the phone.
    case ended
    case signedIn(name: String, email: String)
}

nonisolated struct Tokens: Codable {
    let accessToken: String
    let accessTokenExpiresAt: Date
    let refreshToken: String
}

nonisolated struct Me: Decodable {
    struct Profile: Decodable {
        let id: String
        let displayName: String
    }

    let id: String
    let email: String
    let profile: Profile
}

// Not kept until the user answers about another account's records on the phone.
struct PendingSignIn {
    let tokens: Tokens
    let me: Me
    var userId: String { me.id }
}

nonisolated private struct Session: Codable {
    var tokens: Tokens
    var profileId: String
    var name: String
    var email: String
    var cursor: Int64 = 0
}

@Observable
final class Account {
    private(set) var state = AccountState.signedOut
    private var session: Session? {
        didSet {
            if let session, let data = try? SyncJSON.encoder.encode(session) { Keychain.write(data) } else { Keychain.delete() }
        }
    }

    init() {
        // The Keychain outlives the app; a new install starts signed out.
        if !UserDefaults.standard.bool(forKey: Keys.installed) {
            Keychain.delete()
            UserDefaults.standard.set(true, forKey: Keys.installed)
        }
        session = Keychain.read().flatMap { try? SyncJSON.decoder.decode(Session.self, from: $0) }
        state = session.map { .signedIn(name: $0.name, email: $0.email) }
            ?? (UserDefaults.standard.bool(forKey: Keys.ended) ? .ended : .signedOut)
    }

    // Travels with the records, so a sign-in to another account on this phone is noticed.
    var owner: String? { UserDefaults.standard.string(forKey: Keys.owner) }

    var serverProfileId: String? { session?.profileId }

    var cursor: Int64 {
        get { session?.cursor ?? 0 }
        set { session?.cursor = newValue }
    }

    func register(name: String, email: String, password: String) async throws -> PendingSignIn {
        let body = try SyncJSON.encoder.encode([
            "email": email, "password": password, "displayName": name, "timeZone": TimeZone.current.identifier,
        ])
        return try await pending(SyncJSON.decoder.decode(Tokens.self, from: apiRequest("POST", "/v1/auth/register", body: body)))
    }

    func signIn(email: String, password: String) async throws -> PendingSignIn {
        let body = try SyncJSON.encoder.encode(["email": email, "password": password])
        return try await pending(SyncJSON.decoder.decode(Tokens.self, from: apiRequest("POST", "/v1/auth/login", body: body)))
    }

    func keep(_ pending: PendingSignIn) {
        session = Session(tokens: pending.tokens, profileId: pending.me.profile.id, name: pending.me.profile.displayName, email: pending.me.email)
        UserDefaults.standard.set(pending.me.id, forKey: Keys.owner)
        UserDefaults.standard.set(false, forKey: Keys.ended)
        state = .signedIn(name: pending.me.profile.displayName, email: pending.me.email)
    }

    func discard(_ pending: PendingSignIn) async {
        await endOnServer(pending.tokens.refreshToken)
    }

    // Called by Sync.signOut, after the last push.
    func signOut() async {
        if let refreshToken = session?.tokens.refreshToken { await endOnServer(refreshToken) }
        session = nil
        state = .signedOut
    }

    // Sync calls this one at a time: a refresh token works only once.
    func authorized<T>(_ call: (String) async throws -> T) async throws -> T {
        guard let tokens = session?.tokens else { throw HTTPError(status: 401) }
        if tokens.accessTokenExpiresAt > .now.addingTimeInterval(60) {
            do {
                return try await call(tokens.accessToken)
            } catch let error as HTTPError where error.status == 401 {}
        }
        return try await call(refresh())
    }

    private func refresh() async throws -> String {
        guard let refreshToken = session?.tokens.refreshToken else { throw HTTPError(status: 401) }
        do {
            let body = try SyncJSON.encoder.encode(["refreshToken": refreshToken])
            let tokens = try SyncJSON.decoder.decode(Tokens.self, from: await apiRequest("POST", "/v1/auth/refresh", body: body))
            session?.tokens = tokens
            return tokens.accessToken
        } catch let error as HTTPError where error.status == 401 {
            session = nil
            UserDefaults.standard.set(true, forKey: Keys.ended)
            state = .ended
            throw error
        }
    }

    private func pending(_ tokens: Tokens) async throws -> PendingSignIn {
        let me = try SyncJSON.decoder.decode(Me.self, from: await apiRequest("GET", "/v1/me", token: tokens.accessToken))
        return PendingSignIn(tokens: tokens, me: me)
    }

    private func endOnServer(_ refreshToken: String) async {
        // Offline: the session stays open on the server until it runs out.
        _ = try? await apiRequest("POST", "/v1/auth/logout", body: SyncJSON.encoder.encode(["refreshToken": refreshToken]))
    }
}

private enum Keys {
    static let installed = "installed"
    static let ended = "signInEnded"
    static let owner = "recordsOwner"
}

// This device only, so a new phone signs in again.
nonisolated private enum Keychain {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "app.mediapp.session"]
    }

    static func read() -> Data? {
        var query = query
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        return SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess ? item as? Data : nil
    }

    static func write(_ data: Data) {
        delete()
        var query = query
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(query as CFDictionary, nil)
    }

    static func delete() {
        SecItemDelete(query as CFDictionary)
    }
}
