//
//  AuthSession.swift
//  CryptoTracker
//
//  Phase 7A: who is signed in, and with which tokens.
//

import Combine
import Foundation

/// The signed-in person, as `GET /v1/me` describes them.
nonisolated struct Account: Codable, Equatable, Sendable {
    let id: String
    let email: String
    let name: String
}

/// What the app knows about signing in. Three states, not two, and the third is the lesson:
///
/// - `.guest`: nobody ever signed in on this phone (or they signed out). The market and a local portfolio work.
/// - `.signedIn`: tokens and an account. The sync runs.
/// - `.expired`: the refresh token was refused (30 days unused, revoked, a password change elsewhere). The
///   tokens are gone, but the app still REMEMBERS whose data is on the phone. Signing in again as the same
///   person keeps it, unsent changes included; someone else signing in gets a clean phone.
nonisolated enum SessionState: Equatable, Sendable {
    case guest
    case signedIn(Account)
    case expired(Account)

    var account: Account? {
        switch self {
        case .guest: nil
        case .signedIn(let account), .expired(let account): account
        }
    }

    var isSignedIn: Bool {
        if case .signedIn = self { return true }
        return false
    }
}

/// Remembers the account in UserDefaults: not a secret (it's shown on the screen), and it must outlive the
/// tokens (see `.expired`). A protocol so tests keep it in memory.
protocol AccountStore: AnyObject {
    func load() -> Account?
    func save(_ account: Account)
    func clear()
}

final class UserDefaultsAccountStore: AccountStore {
    private let defaults: UserDefaults
    private let key = "cryptotracker.account"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> Account? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Account.self, from: $0) }
    }

    func save(_ account: Account) {
        defaults.set(try? JSONEncoder().encode(account), forKey: key)
    }

    func clear() {
        defaults.removeObject(forKey: key)
    }
}

final class InMemoryAccountStore: AccountStore {
    private var account: Account?

    init(_ account: Account? = nil) {
        self.account = account
    }

    func load() -> Account? { account }
    func save(_ account: Account) { self.account = account }
    func clear() { account = nil }
}

/// The one owner of the tokens and the account. Main-actor isolated: `APIClient`'s shared refresh and every
/// screen read it from the main actor, so there is no lock to get wrong.
///
/// Published through a `CurrentValueSubject`, like every other stream in this app: the sync engine and the
/// Settings screen subscribe to `state`, and a late subscriber gets the current value at once.
@MainActor
final class AuthSession {
    private let tokenStore: TokenStore
    private let accountStore: AccountStore
    private let subject: CurrentValueSubject<SessionState, Never>

    private(set) var tokens: AuthTokens? {
        didSet { tokensSubject.send(tokens?.accessToken) }
    }
    /// Phase 7B: the access token, published. `state` doesn't change on a refresh (same person, same
    /// state), but the live stream must sign in again with the new token, so it watches this too.
    private let tokensSubject = CurrentValueSubject<String?, Never>(nil)

    var state: AnyPublisher<SessionState, Never> { subject.removeDuplicates().eraseToAnyPublisher() }
    var current: SessionState { subject.value }

    /// Phase 7B: the token the live stream should be signed in with: the access token while signed in,
    /// nil otherwise. (Mid sign-in there are tokens but nobody's account yet: the stream waits for the account,
    /// as the sync does.)
    var streamToken: String? { current.isSignedIn ? tokens?.accessToken : nil }

    /// Every change of `streamToken`: sign-in, each refresh, expiry, sign-out.
    var streamTokenChanges: AnyPublisher<String?, Never> {
        subject.combineLatest(tokensSubject)
            .map { state, token in state.isSignedIn ? token : nil }
            .removeDuplicates()
            .eraseToAnyPublisher()
    }

    init(tokenStore: TokenStore, accountStore: AccountStore) {
        self.tokenStore = tokenStore
        self.accountStore = accountStore
        let tokens = tokenStore.load()
        let account = accountStore.load()
        if account == nil, tokens != nil {
            // Tokens but no account: the app was killed halfway through signing in. Start over.
            tokenStore.clear()
        }
        self.subject = CurrentValueSubject(Self.state(tokens: account == nil ? nil : tokens, account: account))
        self.tokens = account == nil ? nil : tokens
        tokensSubject.send(self.tokens?.accessToken) // didSet doesn't run in init
    }

    /// After sign-in and after every refresh (the refresh token rotates).
    func update(_ tokens: AuthTokens) {
        self.tokens = tokens
        tokenStore.save(tokens)
        publish()
    }

    /// The first step of signing in: the new tokens, and NOBODY's account for a moment, so no sync can start
    /// for the previous person while the app finds out who just signed in (`GET /me`).
    func beginSignIn(_ tokens: AuthTokens) {
        accountStore.clear()
        self.tokens = tokens
        tokenStore.save(tokens)
        subject.send(.guest)
    }

    /// Signing in failed halfway: back to how it was before (the previous person's account, without tokens).
    func abandonSignIn(restoring previous: Account?) {
        tokens = nil
        tokenStore.clear()
        if let previous { accountStore.save(previous) } else { accountStore.clear() }
        publish()
    }

    /// The last step of signing in: now the app knows whose data it holds.
    func setAccount(_ account: Account) {
        accountStore.save(account)
        publish(account: account)
    }

    /// The refresh token was refused: drop the tokens, remember the person (`.expired`).
    func expire() {
        tokens = nil
        tokenStore.clear()
        publish()
    }

    /// Sign-out: forget everything. (The caller clears the account's data from the phone.)
    func signOut() {
        tokens = nil
        tokenStore.clear()
        accountStore.clear()
        subject.send(.guest)
    }

    private func publish(account: Account? = nil) {
        subject.send(Self.state(tokens: tokens, account: account ?? accountStore.load()))
    }

    private static func state(tokens: AuthTokens?, account: Account?) -> SessionState {
        guard let account else { return .guest }
        return tokens == nil ? .expired(account) : .signedIn(account)
    }
}

/// A UUID made once per installation, sent at login as `X-Installation-ID` (the server ties the login to
/// it, and ends an older session on the same installation). UserDefaults, NOT the Keychain: Keychain items
/// survive a reinstall, and a reinstall is a new installation (API_CONTRACT.md says so).
nonisolated enum InstallationID {
    static func current(defaults: UserDefaults = .standard) -> String {
        let key = "cryptotracker.installationId"
        if let existing = defaults.string(forKey: key) { return existing }
        let id = UUID().uuidString.lowercased()
        defaults.set(id, forKey: key)
        return id
    }
}
