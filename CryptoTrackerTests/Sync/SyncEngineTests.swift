//
//  SyncEngineTests.swift
//  CryptoTrackerTests
//
//  Phase 7A: the two-way sync, against a fake server, with the real SwiftData stores.
//

import Foundation
import SwiftData
import Testing
@testable import CryptoTracker

/// A clock that moves one second per reading, so "starred first" and "dragged last" are never a tie.
@MainActor
final class SteppingClock {
    private var current = Date(timeIntervalSince1970: 1_797_000_000)
    func now() -> Date {
        current = current.addingTimeInterval(1)
        return current
    }
}

/// Everything a sync touches, wired the way `AppEnvironment` wires it, but in memory.
@MainActor
struct SyncHarness {
    let container: ModelContainer
    let server = FakeAccountServer()
    let clock = SteppingClock()
    let watchlist: SwiftDataWatchlistRepository
    let portfolio: SwiftDataPortfolioRepository
    let settings: UserDefaultsSettingsStore
    let book: SyncBook
    let session: AuthSession
    let engine: SyncEngine

    init(signedIn: Bool = true) throws {
        container = try PersistenceController.makeContainer(inMemory: true)
        let clock = self.clock
        watchlist = SwiftDataWatchlistRepository(container: container, now: { clock.now() })
        portfolio = SwiftDataPortfolioRepository(container: container, now: { clock.now() })
        settings = UserDefaultsSettingsStore(defaults: UserDefaults(suiteName: "sync-\(UUID().uuidString)")!)
        book = SyncBook(defaults: UserDefaults(suiteName: "sync-book-\(UUID().uuidString)")!)
        session = AuthSession(tokenStore: InMemoryTokenStore(), accountStore: InMemoryAccountStore())
        if signedIn {
            session.beginSignIn(AuthTokens(accessToken: "a", refreshToken: "r"))
            session.setAccount(Account(id: "user-1", email: "demo@cryptotracker.app", name: "Demo"))
        }
        engine = SyncEngine(
            api: server, session: session, watchlist: watchlist, portfolio: portfolio,
            settings: settings, book: book, debounce: .milliseconds(10), now: { clock.now() }
        )
    }

    var starred: [String] { watchlist.current.coinIDs }
    var pending: Int { engine.currentStatus.pendingChanges }
    var problem: String? { engine.currentStatus.problem }
}

private func at(_ seconds: TimeInterval) -> Date { Date(timeIntervalSince1970: 1_797_000_000 + seconds) }

@Suite("Sync engine: watchlist", .serialized)
@MainActor
struct SyncWatchlistTests {

    @Test("Stars and unstars go up, oldest change first, then the server's list comes back")
    func pushesStarsThenPulls() async throws {
        let h = try SyncHarness()
        h.server.watchlistItems = [WatchlistItemDTO(coinId: "cardano", addedAt: "2026-12-01T00:00:00.000Z")]
        try h.watchlist.replaceSynced(with: h.server.watchlistItems)
        try h.watchlist.toggle("bitcoin")
        try h.watchlist.toggle("solana")
        try h.watchlist.toggle("cardano") // unstar a synced one

        await h.engine.syncNow()

        // Cardano was starred (on the server) long before the new stars, so its unstar is sent first.
        #expect(h.server.log.prefix(3) == ["DELETE cardano", "PUT bitcoin", "PUT solana"])
        #expect(h.server.watchlistItems.map(\.coinId) == ["bitcoin", "solana"])
        #expect(h.starred == ["bitcoin", "solana"])
        #expect(h.pending == 0)
        #expect(h.problem == nil)
    }

    @Test("A drag goes up as 'after the coin now before it', computed when it is sent")
    func dragIsAMove() async throws {
        let h = try SyncHarness()
        h.server.watchlistItems = ["bitcoin", "ethereum", "solana"].map { WatchlistItemDTO(coinId: $0, addedAt: "2026-12-01T00:00:00.000Z") }
        try h.watchlist.replaceSynced(with: h.server.watchlistItems)

        try h.watchlist.move(fromOffsets: [2], toOffset: 0) // solana to the top
        try h.watchlist.move(fromOffsets: [2], toOffset: 1) // ethereum after solana
        await h.engine.syncNow()

        #expect(h.server.log.filter { $0.hasPrefix("MOVE") } == ["MOVE solana after top", "MOVE ethereum after solana"])
        #expect(h.server.watchlistItems.map(\.coinId) == ["solana", "ethereum", "bitcoin"])
        #expect(h.starred == ["solana", "ethereum", "bitcoin"])
        #expect(h.pending == 0)
    }

    @Test("A coin the server refuses to star is unstarred here, with a message")
    func refusedStar() async throws {
        let h = try SyncHarness()
        try h.watchlist.toggle("delisted-coin")

        await h.engine.syncNow()

        #expect(h.starred.isEmpty)
        #expect(h.problem?.contains("delisted-coin") == true)
        #expect(h.problem?.hasSuffix("..") == false)
    }

    @Test("Unstarring a coin another phone already removed is fine (404 = done)")
    func unstarAlreadyGone() async throws {
        let h = try SyncHarness()
        try h.watchlist.replaceSynced(with: [WatchlistItemDTO(coinId: "aptos", addedAt: "2026-12-01T00:00:00.000Z")])
        try h.watchlist.toggle("aptos")

        await h.engine.syncNow()

        #expect(h.starred.isEmpty)
        #expect(h.problem == nil)
    }

    @Test("A star added on another device appears; one removed there disappears")
    func pullBringsOtherDevices() async throws {
        let h = try SyncHarness()
        try h.watchlist.replaceSynced(with: [WatchlistItemDTO(coinId: "aptos", addedAt: "2026-12-01T00:00:00.000Z")])
        h.server.watchlistItems = [WatchlistItemDTO(coinId: "ethereum", addedAt: "2026-12-02T00:00:00.000Z")]

        await h.engine.syncNow()

        #expect(h.starred == ["ethereum"])
    }
}

@Suite("Sync engine: transactions", .serialized)
@MainActor
struct SyncTransactionTests {

    @Test("Creates go up in replay order: the purchase before the sale it pays for")
    func createsInReplayOrder() async throws {
        let h = try SyncHarness()
        // Saved in the "wrong" order: the sale first (a back-dated purchase entered afterwards).
        try h.portfolio.save(.fixture(coinID: "bitcoin", type: .sell, amount: 1, executedAt: at(200)))
        try h.portfolio.save(.fixture(coinID: "bitcoin", amount: 2, executedAt: at(100)))

        await h.engine.syncNow()

        #expect(h.server.log.filter { $0.hasPrefix("POST") } == ["POST BUY 2 bitcoin", "POST SELL 1 bitcoin"])
        #expect(h.server.stored.count == 2)
        #expect(h.portfolio.current.allSatisfy { !$0.isPending })
        #expect(h.problem == nil)
    }

    @Test("The server's copy replaces the phone's: its usdRate and rate day")
    func serverCopyStored() async throws {
        let h = try SyncHarness()
        try h.portfolio.save(.fixture(coinID: "solana", amount: 3, currency: .eur))

        await h.engine.syncNow()

        let saved = try #require(h.portfolio.current.first)
        #expect(saved.usdRate == Decimal(string: "0.9")!)
        #expect(saved.rateDay == "2026-12-11")
    }

    @Test("A transaction the server refuses is removed here, with a message saying which")
    func refusedCreate() async throws {
        let h = try SyncHarness()
        // A sale with nothing held on the account: OVERSOLD.
        try h.portfolio.save(.fixture(coinID: "ethereum", type: .sell, amount: 1))

        await h.engine.syncNow()

        #expect(h.portfolio.current.isEmpty)
        #expect(h.problem == "The sale of 1 ethereum wasn't saved: That sells more than you held.")
    }

    @Test("Deletes go up in REVERSE replay order: the sale before the purchase it needed")
    func deletesInReverseOrder() async throws {
        let h = try SyncHarness()
        let buy = Transaction.fixture(coinID: "bitcoin", amount: 1, executedAt: at(100))
        let sell = Transaction.fixture(coinID: "bitcoin", type: .sell, amount: 1, executedAt: at(200))
        for transaction in [buy, sell] {
            h.server.store(transaction)
            try h.portfolio.storeServerCopy(transaction)
        }
        try h.portfolio.delete(id: buy.id)
        try h.portfolio.delete(id: sell.id)

        await h.engine.syncNow()

        let deletes = h.server.log.filter { $0.hasPrefix("DELETE") }
        #expect(deletes == ["DELETE \(sell.id.uuidString.lowercased().prefix(8))", "DELETE \(buy.id.uuidString.lowercased().prefix(8))"])
        #expect(h.server.stored.isEmpty)
        #expect(h.problem == nil)
    }

    @Test("A refused delete is undone: the transaction comes back from the pull")
    func refusedDeleteRestored() async throws {
        let h = try SyncHarness()
        let buy = Transaction.fixture(coinID: "bitcoin", amount: 1, executedAt: at(100))
        let sell = Transaction.fixture(coinID: "bitcoin", type: .sell, amount: 1, executedAt: at(200))
        for transaction in [buy, sell] {
            h.server.store(transaction)
            try h.portfolio.storeServerCopy(transaction)
        }
        try h.portfolio.delete(id: buy.id) // the sale still needs it, on the server

        await h.engine.syncNow()

        #expect(h.portfolio.current.count == 2)
        #expect(h.problem?.contains("wasn't deleted") == true)
    }

    @Test("An edit to a transaction deleted on another phone is dropped, saying so")
    func editOfDeletedElsewhere() async throws {
        let h = try SyncHarness()
        var row = Transaction.fixture(coinID: "solana")
        try h.portfolio.storeServerCopy(row) // the server no longer has it
        row.amount = 4
        try h.portfolio.save(row)

        await h.engine.syncNow()

        #expect(h.portfolio.current.isEmpty)
        #expect(h.problem?.contains("deleted on another device") == true)
    }

    @Test("An edit made while the create was on its way stays pending, as an update")
    func editDuringUpload() async throws {
        let h = try SyncHarness()
        var row = Transaction.fixture(coinID: "solana", amount: 1)
        try h.portfolio.save(row)
        h.server.duringNextCall = {
            row.amount = 5
            try? h.portfolio.save(row)
        }

        await h.engine.syncNow()

        // The server got 1, then (rerun of the same sync? no: next sync) the 5 is still waiting.
        #expect(try h.portfolio.pendingRecords().map(\.syncState) == [.pendingUpdate])
        #expect(h.portfolio.current.first?.amount == 5)

        await h.engine.syncNow()
        #expect(h.server.stored.values.first?.amount == "5")
        #expect(h.pending == 0)
    }

    @Test("Every page of transactions is pulled")
    func pullsEveryPage() async throws {
        let h = try SyncHarness()
        for second in 1...5 {
            h.server.store(.fixture(coinID: "bitcoin", executedAt: at(TimeInterval(second))))
        }

        await h.engine.syncNow()

        #expect(h.portfolio.current.count == 5)
        #expect(h.server.log.filter { $0.hasPrefix("GET transactions") }.count == 3) // pages of 2
    }
}

@Suite("Sync engine: settings, merge and failures", .serialized)
@MainActor
struct SyncFlowTests {

    @Test("Only the changed settings field is sent, and the account's settings come back")
    func settingsPatch() async throws {
        let h = try SyncHarness()
        h.settings.setCurrency(.eur)
        h.engine.settingChanged(.currency)

        await h.engine.syncNow()

        #expect(h.server.log.contains("PATCH settings EUR -"))
        #expect(h.book.dirtySettings.isEmpty)
    }

    @Test("The account's settings win when nothing was changed here")
    func accountSettingsApplied() async throws {
        let h = try SyncHarness()
        h.server.accountSettings = AccountSettingsDTO(currency: "GBP", appearance: "DARK", updatedAt: "2026-12-01T00:00:00.000Z")

        await h.engine.syncNow()

        #expect(h.settings.current.currency == .gbp)
        #expect(h.settings.current.appearance == .dark)
    }

    @Test("The first sign-in imports the phone's stars in its order, and its settings if the account has none")
    func firstSignInMerges() async throws {
        let h = try SyncHarness()
        try h.watchlist.toggle("solana")
        try h.watchlist.toggle("bitcoin")
        try h.watchlist.toggle("gone-coin")
        h.settings.setCurrency(.jpy)
        h.engine.beginMerge()

        await h.engine.syncNow()

        #expect(h.server.log.first == "IMPORT solana,bitcoin,gone-coin")
        #expect(h.server.watchlistItems.map(\.coinId) == ["solana", "bitcoin"])
        #expect(h.starred == ["solana", "bitcoin"])
        #expect(h.server.accountSettings.currency == "JPY") // the account had none
        #expect(h.problem?.contains("gone-coin") == true)
        #expect(!h.book.mergePending)
    }

    @Test("At the first sign-in, an account that already has settings keeps them")
    func mergeKeepsAccountSettings() async throws {
        let h = try SyncHarness()
        h.settings.setCurrency(.jpy)
        h.server.accountSettings = AccountSettingsDTO(currency: "EUR", appearance: "SYSTEM", updatedAt: "2026-12-01T00:00:00.000Z")
        h.engine.beginMerge()

        await h.engine.syncNow()

        #expect(!h.server.log.contains { $0.hasPrefix("PATCH settings") })
        #expect(h.settings.current.currency == .eur)
    }

    @Test("A temporary failure stops the sync and keeps everything pending")
    func temporaryFailureAborts() async throws {
        let h = try SyncHarness()
        try h.watchlist.toggle("bitcoin")
        try h.portfolio.save(.fixture())
        h.server.failNext = .network

        await h.engine.syncNow()

        #expect(h.pending == 2)
        #expect(h.problem != nil)
        #expect(h.server.log.count == 1) // nothing after the failure
        #expect(h.engine.currentStatus.lastSyncedAt == nil)
    }

    @Test("A session that ended stops the sync with 'sign in again', and drops nothing")
    func sessionEndAborts() async throws {
        let h = try SyncHarness()
        try h.portfolio.save(.fixture())
        h.server.failNext = .sessionExpired

        await h.engine.syncNow()

        #expect(h.problem == SyncEngine.sessionEnded)
        #expect(h.portfolio.current.count == 1)
        #expect(h.pending == 1)
    }

    @Test("Signed out, a sync does nothing at all")
    func guestDoesNothing() async throws {
        let h = try SyncHarness(signedIn: false)
        try h.watchlist.toggle("bitcoin")

        await h.engine.syncNow()

        #expect(h.server.log.isEmpty)
    }

    @Test("Ten quick requests become one sync")
    func requestsAreDebounced() async throws {
        let h = try SyncHarness()
        for _ in 0..<10 { h.engine.requestSync() }

        #expect(await waitUntil { h.engine.currentStatus.lastSyncedAt != nil })
        try await Task.sleep(for: .milliseconds(50))
        #expect(h.server.log.filter { $0 == "GET watchlist" }.count == 1)
    }

    @Test("A sync asked for while one runs runs again afterwards, not alongside")
    func overlappingSyncsSerialize() async throws {
        let h = try SyncHarness()
        try h.watchlist.toggle("bitcoin")
        h.server.duringNextCall = {
            try? h.watchlist.toggle("solana")
            Task { await h.engine.syncNow() }
        }

        await h.engine.syncNow()

        #expect(await waitUntil { h.pending == 0 && !h.engine.currentStatus.isSyncing })
        #expect(h.server.watchlistItems.map(\.coinId) == ["bitcoin", "solana"])
    }

    @Test("Reset empties the account's data and the bookkeeping, after any running sync")
    func resetClears() async throws {
        let h = try SyncHarness()
        try h.watchlist.toggle("bitcoin")
        try h.portfolio.save(.fixture())
        h.engine.settingChanged(.currency)

        await h.engine.reset {
            try h.watchlist.clear()
            try h.portfolio.clear()
        }

        #expect(h.starred.isEmpty)
        #expect(h.portfolio.current.isEmpty)
        #expect(h.book.dirtySettings.isEmpty)
        #expect(h.pending == 0)
    }

    @Test("The replay order: time, then coins in before coins out, then id")
    func replayOrder() {
        let a = Transaction.fixture(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, type: .sell, executedAt: at(1))
        let b = Transaction.fixture(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, type: .buy, executedAt: at(1))
        let c = Transaction.fixture(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, type: .buy, executedAt: at(1))
        let d = Transaction.fixture(type: .sell, executedAt: at(0))
        #expect([a, b, c, d].sorted(by: SyncEngine.replayOrder).map(\.id) == [d.id, c.id, b.id, a.id])
    }

    @Test("A reason is the server's sentence without its full stop")
    func reasonText() {
        #expect(SyncEngine.reason(.validation("Too many.")) == "Too many")
        #expect(SyncEngine.reason(.validation("")) == "refused")
    }

    @Test("Which failures stop the whole sync")
    func fatalErrors() {
        #expect(SyncEngine.isFatal(.network))
        #expect(SyncEngine.isFatal(.sessionExpired))
        #expect(SyncEngine.isFatal(FakeAccountServer.refused("UNAUTHORIZED", 401)))
        #expect(SyncEngine.isFatal(FakeAccountServer.refused("UNAVAILABLE", 503)))
        #expect(SyncEngine.isFatal(FakeAccountServer.refused("RATE_LIMITED", 429)))
        #expect(!SyncEngine.isFatal(FakeAccountServer.refused("OVERSOLD", 422)))
        #expect(!SyncEngine.isFatal(FakeAccountServer.refused("NOT_FOUND", 404)))
    }
}

@Suite("Sign-in: whose data is it?", .serialized)
@MainActor
struct AuthRepositoryTests {

    private func makeAuth(_ h: SyncHarness) -> AuthRepository {
        AuthRepository(api: h.server, session: h.session, sync: h.engine, firstSyncWait: .seconds(2)) {
            try h.watchlist.clear()
            try h.portfolio.clear()
        }
    }

    @Test("The first sign-in on this phone merges its data into the account")
    func firstSignInMerges() async throws {
        let h = try SyncHarness(signedIn: false)
        try h.watchlist.toggle("bitcoin")

        let account = try await makeAuth(h).login(email: " demo@cryptotracker.app ", password: "secret-pass")

        #expect(account.id == "user-1")
        #expect(h.session.current.isSignedIn)
        #expect(h.server.log.first == "login demo@cryptotracker.app") // trimmed
        #expect(h.server.log.contains("IMPORT bitcoin"))
        #expect(h.server.watchlistItems.map(\.coinId) == ["bitcoin"])
    }

    @Test("A different person signing in doesn't get the last person's data")
    func differentAccountStartsClean() async throws {
        let h = try SyncHarness(signedIn: false)
        h.session.beginSignIn(AuthTokens(accessToken: "old", refreshToken: "old"))
        h.session.setAccount(Account(id: "someone-else", email: "x@y.z", name: "X"))
        h.session.expire()
        try h.portfolio.save(.fixture(coinID: "solana"))

        try await makeAuth(h).login(email: "demo@cryptotracker.app", password: "secret-pass")

        #expect(h.portfolio.current.isEmpty)
        #expect(!h.server.log.contains { $0.hasPrefix("POST") })
    }

    @Test("The same person signing in again keeps their unsent changes")
    func sameAccountKeepsChanges() async throws {
        let h = try SyncHarness()
        h.session.expire()
        try h.portfolio.save(.fixture(coinID: "solana"))

        try await makeAuth(h).login(email: "demo@cryptotracker.app", password: "secret-pass")

        #expect(h.server.stored.count == 1)
        #expect(h.portfolio.current.count == 1)
    }

    @Test("If who-am-I fails, the phone is left as it was, not half signed in")
    func meFailureRestores() async throws {
        let h = try SyncHarness(signedIn: false)
        h.server.failCalls["me"] = .network

        await #expect(throws: AppError.network) {
            try await makeAuth(h).login(email: "demo@cryptotracker.app", password: "secret-pass")
        }
        #expect(h.session.current == .guest)
    }

    @Test("Signing out tells the server, forgets the tokens and removes the account's data")
    func logout() async throws {
        let h = try SyncHarness()
        try h.watchlist.toggle("bitcoin")
        let settingsBefore = h.settings.current

        await makeAuth(h).logout()

        #expect(h.server.log.contains("logout"))
        #expect(h.session.current == .guest)
        #expect(h.session.tokens == nil)
        #expect(h.starred.isEmpty)
        #expect(h.settings.current == settingsBefore) // this phone's preferences stay
    }

    @Test("Signing out offline still signs out")
    func logoutOffline() async throws {
        let h = try SyncHarness()
        h.server.failCalls["logout"] = .network

        await makeAuth(h).logout()

        #expect(h.session.current == .guest)
    }
}

@Suite("Sign-in screen", .serialized)
@MainActor
struct SignInViewModelTests {

    private func makeModel() throws -> (SignInViewModel, SyncHarness) {
        let h = try SyncHarness(signedIn: false)
        let auth = AuthRepository(api: h.server, session: h.session, sync: h.engine, firstSyncWait: .seconds(2)) {}
        return (SignInViewModel(auth: auth), h)
    }

    @Test("The button waits for an email that looks like one and an 8-character password")
    func canSubmit() throws {
        let (model, _) = try makeModel()
        model.email = "demo@cryptotracker.app"
        model.password = "short"
        #expect(!model.canSubmit)
        model.password = "long-enough"
        #expect(model.canSubmit)
        model.email = "not-an-email"
        #expect(!model.canSubmit)
    }

    @Test("Signing up also needs a name")
    func signUpNeedsName() throws {
        let (model, _) = try makeModel()
        model.mode = .signUp
        model.email = "new@cryptotracker.app"
        model.password = "long-enough"
        #expect(!model.canSubmit)
        model.name = "New"
        #expect(model.canSubmit)
    }

    @Test("A wrong password reads as such, and the sheet stays open")
    func wrongPassword() async throws {
        let (model, h) = try makeModel()
        h.server.failCalls["login"] = FakeAccountServer.refused("UNAUTHORIZED", 401, "Incorrect email or password")
        model.email = "demo@cryptotracker.app"
        model.password = "wrong-password"

        #expect(await model.submit() == false)
        #expect(model.error == .validation("That email and password don't match an account."))
        #expect(model.password == "wrong-password") // kept, so a typo can be fixed
    }

    @Test("A successful sign-in closes the sheet and forgets the password")
    func success() async throws {
        let (model, h) = try makeModel()
        model.email = "demo@cryptotracker.app"
        model.password = "right-password"

        #expect(await model.submit())
        #expect(model.password.isEmpty)
        #expect(model.error == nil)
        #expect(h.session.current.isSignedIn)
    }

    @Test("Signing up registers, then signs in")
    func signUp() async throws {
        let (model, h) = try makeModel()
        model.mode = .signUp
        model.name = "New"
        model.email = "new@cryptotracker.app"
        model.password = "long-enough"

        #expect(await model.submit())
        #expect(h.server.log.prefix(2) == ["register new@cryptotracker.app", "login new@cryptotracker.app"])
    }
}

@Suite("Sign-out warning", .serialized)
@MainActor
struct SignOutWarningTests {

    @Test("Signing out warns about changes that would be lost")
    func warnsAboutPendingChanges() async throws {
        let name = "signout-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let container = try PersistenceController.makeContainer(inMemory: true)
        let environment = AppEnvironment(
            marketService: FakeMarketService(latency: .zero),
            modelContainer: container,
            settingsRepository: UserDefaultsSettingsStore(defaults: UserDefaults(suiteName: name)!)
        )
        let model = environment.makeSettingsViewModel()
        #expect(!model.signOutWarning.contains("lost"))

        try SwiftDataWatchlistRepository(container: container).toggle("bitcoin")
        environment.syncEngine.requestSync() // republishes the pending count (signed out, so nothing is sent)

        #expect(await waitUntil { model.signOutWarning.hasPrefix("1 change hasn't reached your account yet") })
    }
}
