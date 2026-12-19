//
//  AuthRepository.swift
//  CryptoTracker
//
//  Phase 7A: sign-in, sign-up and sign-out.
//

import Foundation

/// Sign-in, sign-up and sign-out against the API (Android's `AuthRepositoryImpl`).
///
/// ```text
/// login    POST /auth/login (form, + X-Installation-ID) → tokens, in the Keychain
///          GET /me → who I am, in UserDefaults (not secret)
///          → the first sync (waited for, briefly, so the next screen shows the account's data)
/// signUp   POST /auth/register → then the same login (register returns no tokens)
/// logout   POST /auth/logout (revokes the refresh token; best effort) → wipe the account's data
/// ```
///
/// **Whose data is on this phone decides what a sign-in does:**
///
/// ```text
/// nobody's (a guest)        the phone's stars and transactions go to the account (the import)
/// the same person, again    their unsent changes are kept, and sent
/// a DIFFERENT person        the previous person's data is removed first: it must never reach
///                           someone else's account
/// ```
///
/// CryptoTracker works without an account, so there is no sign-in wall: a session that ends just stops the
/// sync, and Settings offers "Sign in again".
@MainActor
final class AuthRepository {
    private let api: AccountService
    private let session: AuthSession
    private let sync: SyncEngine
    private let clearAccountData: () throws -> Void
    private let firstSyncWait: Duration

    init(
        api: AccountService,
        session: AuthSession,
        sync: SyncEngine,
        firstSyncWait: Duration = .seconds(8),
        clearAccountData: @escaping () throws -> Void
    ) {
        self.api = api
        self.session = session
        self.sync = sync
        self.firstSyncWait = firstSyncWait
        self.clearAccountData = clearAccountData
    }

    @discardableResult
    func login(email: String, password: String) async throws -> Account {
        let tokens = try await api.login(email: email.trimmingCharacters(in: .whitespaces), password: password)

        // Whose data is on this phone? Forgotten for a moment (`beginSignIn`), so a sync can't start for the
        // wrong account while we find out who just signed in.
        let previous = session.current.account
        session.beginSignIn(tokens)
        let account: Account
        do {
            let me = try await api.me()
            account = Account(id: me.id, email: me.email, name: me.name)
        } catch {
            session.abandonSignIn(restoring: previous) // half signed in is worse than not signed in
            throw error
        }

        if previous == nil {
            sync.beginMerge()
        } else if previous?.id != account.id {
            await sync.reset(clearData: clearAccountData)
        } else {
            sync.clearProblem() // the same person: keep their unsent changes
        }
        session.setAccount(account)

        // The first sync. Waited for, but not forever: a slow network must not hold the sign-in screen. The
        // sync itself is an unstructured task, so it carries on if the wait gives up or the screen closes.
        let firstSync = Task { await sync.syncNow() }
        let wait = firstSyncWait
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await firstSync.value }
            group.addTask { try? await Task.sleep(for: wait) }
            await group.next()
            group.cancelAll()
        }
        return account
    }

    @discardableResult
    func signUp(name: String, email: String, password: String) async throws -> Account {
        try await api.register(name: name.trimmingCharacters(in: .whitespaces), email: email.trimmingCharacters(in: .whitespaces), password: password)
        return try await login(email: email, password: password)
    }

    func logout() async {
        if let refreshToken = session.tokens?.refreshToken {
            // Best effort: offline, the refresh token simply expires on its own.
            try? await api.logout(refreshToken: refreshToken)
        }
        session.signOut()
        // The account's watchlist and transactions leave the phone. Kept: the settings (this phone's
        // preferences) and the exchange rates (nobody's data).
        await sync.reset(clearData: clearAccountData)
    }
}
