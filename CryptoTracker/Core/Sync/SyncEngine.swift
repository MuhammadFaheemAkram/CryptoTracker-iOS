//
//  SyncEngine.swift
//  CryptoTracker
//
//  Phase 7A: the phone's watchlist, portfolio and settings, in step with the account.
//

import Combine
import Foundation

/// Keeps the phone's watchlist, portfolio and settings in step with the account on the server.
///
/// **SwiftData is the truth for the screens; this class is the only one that talks to `/v1/me`.** A tap writes
/// the store and returns (so it works offline); the row is marked pending; this engine sends pending rows and
/// then pulls the server's copy. Android's `SyncEngine.kt` is the same class, rule for rule.
///
/// One sync, in order:
///
/// ```text
/// 0. first sign-in on this phone?  upload the phone's own data to the account (the "import")
/// 1. PUSH   unstars and stars, then drags; transactions (create / delete / update); changed settings
/// 2. PULL   the whole watchlist, every page of transactions, the settings: the store becomes the
///           server's copy, except rows changed again while the sync ran (the next sync sends them)
/// ```
///
/// **A failure of the whole sync** (offline, a 5xx, a rate limit, a session that ended) stops it and keeps every
/// pending row as it is; the next trigger tries again. **A refusal of one change** (selling more than the
/// account held, because another phone sold first; a coin the market no longer lists) undoes that change on
/// this phone, lets the pull bring back the server's version, and says why: never a loop that resends a change
/// the server will always refuse.
///
/// Triggers (`requestSync`, debounced so a burst of taps is one sync): a write, sign-in, coming back to the app.
/// Nothing happens when nobody is signed in.
@MainActor
final class SyncEngine {
    static let sessionEnded = "Your session ended. Sign in again to sync."

    private let api: AccountService
    private let session: AuthSession
    private let watchlist: WatchlistSyncStore
    private let portfolio: TransactionSyncStore
    private let settings: SettingsRepository
    private let book: SyncBook
    private let debounce: Duration
    private let now: () -> Date

    private let statusSubject = CurrentValueSubject<SyncStatus, Never>(SyncStatus())
    private var isSyncing = false
    /// The sync running now, if any: one at a time.
    private var currentRun: Task<Void, Never>?
    /// A request arrived during a sync: run once more when it ends (it may have new work).
    private var rerunRequested = false
    private var debounceTask: Task<Void, Never>?
    /// The refusals of single changes in this sync, written for people.
    private var problems: [String] = []

    init(
        api: AccountService,
        session: AuthSession,
        watchlist: WatchlistSyncStore,
        portfolio: TransactionSyncStore,
        settings: SettingsRepository,
        book: SyncBook,
        debounce: Duration = .milliseconds(400),
        now: @escaping () -> Date = Date.init
    ) {
        self.api = api
        self.session = session
        self.watchlist = watchlist
        self.portfolio = portfolio
        self.settings = settings
        self.book = book
        self.debounce = debounce
        self.now = now
        publishStatus()
    }

    var status: AnyPublisher<SyncStatus, Never> { statusSubject.removeDuplicates().eraseToAnyPublisher() }
    var currentStatus: SyncStatus { statusSubject.value }

    // MARK: - Triggers

    /// Asks for a sync soon. Ten taps in a second become one sync: each request restarts a short wait.
    func requestSync() {
        publishStatus() // the pending count changed
        debounceTask?.cancel()
        debounceTask = Task { [weak self, debounce] in
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled else { return }
            await self?.syncNow()
        }
    }

    /// A settings field the person changed here: sent at the next sync.
    func settingChanged(_ field: AccountSettingField) {
        book.dirtySettings.insert(field)
        requestSync()
    }

    /// Runs one sync now and returns when it's done (sign-in waits for it, so the first screen after signing
    /// in already shows the account's data). Never throws: the outcome is in `status`.
    func syncNow() async {
        if let currentRun {
            rerunRequested = true
            await currentRun.value
            return
        }
        let run = Task { [weak self] in
            guard let self else { return }
            repeat {
                self.rerunRequested = false
                await self.runOnce()
            } while self.rerunRequested
            // Cleared HERE, in the same main-actor step as the last check above, not after `await run.value`
            // below: in that gap a new request would set `rerunRequested` for a loop that has already ended,
            // and be lost until something else asked for a sync.
            self.currentRun = nil
        }
        currentRun = run
        await run.value
    }

    /// Removes an account's data and the bookkeeping (sign-out, or a different person signing in), AFTER any
    /// running sync: a sync that was halfway through can't write the old account's rows back afterwards.
    func reset(clearData: () throws -> Void) async {
        debounceTask?.cancel()
        if let currentRun { await currentRun.value }
        try? clearData()
        book.clear()
        publishStatus()
    }

    /// The first sign-in on a phone that held nobody's data: its data goes to the account at the next sync.
    func beginMerge() {
        book.mergePending = true
        book.problem = nil
        publishStatus()
    }

    func clearProblem() {
        book.problem = nil
        publishStatus()
    }

    // MARK: - One sync

    private func runOnce() async {
        guard session.current.isSignedIn else { return }
        isSyncing = true
        publishStatus()
        problems = []
        do {
            if book.mergePending {
                try await importPhoneData()
                book.mergePending = false
            }
            try await pushWatchlist()
            try await pushTransactions()
            try await pushSettings()
            try await pull()
            book.lastSyncedAt = now()
            book.problem = problems.first
        } catch is CancellationError {
            // The app is going away: the pending rows are still pending.
        } catch let error as AppError {
            book.problem = Self.isSessionEnd(error) ? Self.sessionEnded : (error.errorDescription ?? "Couldn't sync.")
        } catch {
            book.problem = "Couldn't sync."
        }
        isSyncing = false
        publishStatus()
    }

    // MARK: 0. The first sign-in on this phone

    /// Stars go up in ONE request (`POST /me/watchlist/import`), in the order the person sees them; the server
    /// adds the new ones and reports coins it already had or doesn't list.
    ///
    /// Transactions need nothing here: they're all `pendingCreate`, and `pushTransactions` sends creates in
    /// replay order (a sale after its purchase), which the server's balance check requires.
    ///
    /// Settings chosen as a guest go to the account only if the account never had any (`updatedAt` null);
    /// otherwise the account's win: someone signing in on a new phone expects their own settings.
    private func importPhoneData() async throws {
        // Unstars that never reached any account mean nothing to this one.
        for item in try watchlist.pendingItems() where item.syncState == .pendingRemove {
            try watchlist.delete(item.coinID)
        }

        let stars = try watchlist.visibleItems()
        if !stars.isEmpty {
            let answer = try await api.importWatchlist(stars.map {
                WatchlistItemDTO(coinId: $0.coinID, addedAt: APIDate.format($0.addedAt))
            })
            if let skipped = answer.skipped?.first {
                problems.append("\(skipped.coinId) wasn't added to your watchlist (\(skipped.reason.lowercased())).")
            }
            for star in stars {
                try watchlist.setState(star.coinID, .synced)
                // The import placed them in the phone's order: no drag left to send.
                if let movedAt = star.movedAt { try watchlist.clearMove(star.coinID, ifMovedAt: movedAt) }
            }
            try watchlist.replaceSynced(with: answer.items)
        }

        let account = try await api.settings()
        book.dirtySettings = account.updatedAt == nil ? Set(AccountSettingField.allCases) : []
    }

    // MARK: 1. Push

    /// Unstars (`DELETE`) and stars (`PUT`, which adds at the END, as this app always has), oldest first; then
    /// drags, each as "now after the coin before it", read from the phone's order at that moment.
    private func pushWatchlist() async throws {
        for item in try watchlist.pendingItems().sorted(by: { $0.addedAt < $1.addedAt }) {
            switch item.syncState {
            case .pendingAdd:
                do {
                    _ = try await api.addToWatchlist(coinID: item.coinID)
                    try watchlist.setState(item.coinID, .synced)
                } catch let error as AppError where !Self.isFatal(error) {
                    try watchlist.delete(item.coinID) // a coin no longer listed, or a full watchlist
                    problems.append("Couldn't star \(item.coinID): \(Self.reason(error)).")
                }
            case .pendingRemove:
                do {
                    _ = try await api.removeFromWatchlist(coinID: item.coinID)
                } catch let error as AppError where error.httpStatus == 404 {
                    // Already gone: what was wanted.
                }
                try watchlist.delete(item.coinID)
            default:
                break
            }
        }

        let moves = try watchlist.pendingItems()
            .filter { $0.syncState == .synced && $0.movedAt != nil }
            .sorted { $0.movedAt! < $1.movedAt! }
        for item in moves {
            guard let movedAt = item.movedAt else { continue }
            do {
                _ = try await api.moveInWatchlist(coinID: item.coinID, after: try watchlist.coinBefore(item.coinID))
            } catch let error as AppError where !Self.isFatal(error) {
                // The coin or its neighbour isn't starred on the account any more: the pull shows the real order.
                problems.append("Couldn't move \(item.coinID): \(Self.reason(error)).")
            }
            try watchlist.clearMove(item.coinID, ifMovedAt: movedAt)
        }
    }

    /// Creates in replay order (a sale after its purchase), then deletes in REVERSE replay order (a sale before
    /// the purchase it depended on), then updates.
    private func pushTransactions() async throws {
        let pending = try portfolio.pendingRecords()
        let byReplayOrder: (TransactionSnapshot, TransactionSnapshot) -> Bool = { a, b in
            Self.replayOrder(a.transaction, b.transaction)
        }
        for row in pending.filter({ $0.syncState == .pendingCreate }).sorted(by: byReplayOrder) {
            try await create(row)
        }
        for row in pending.filter({ $0.syncState == .pendingDelete }).sorted(by: byReplayOrder).reversed() {
            try await delete(row)
        }
        for row in pending.filter({ $0.syncState == .pendingUpdate }) {
            try await update(row)
        }
    }

    /// `POST` with the id made on the phone. If this exact upload already reached the server (the answer was
    /// lost), the server answers 200 with what it stored: the retry is harmless.
    private func create(_ row: TransactionSnapshot) async throws {
        do {
            let saved = try await api.createTransaction(TransactionMapper.createBody(row.transaction))
            try storeIfUnchanged(sent: row, saved: saved)
        } catch let error as AppError where !Self.isFatal(error) {
            // Refused for good (more sold than held, a coin not listed, …): it can never be saved as it is.
            try portfolio.remove(id: row.id)
            problems.append("\(Self.describe(row.transaction)) wasn't saved: \(Self.reason(error)).")
        }
    }

    private func delete(_ row: TransactionSnapshot) async throws {
        do {
            try await api.deleteTransaction(id: row.id.uuidString.lowercased())
            try portfolio.remove(id: row.id)
        } catch let error as AppError where !Self.isFatal(error) {
            if error.httpStatus == 404 {
                try portfolio.remove(id: row.id) // already gone (deleted on another phone)
            } else {
                // e.g. deleting a purchase a later sale depends on: undo the delete; the pull restores it.
                try portfolio.setState(id: row.id, .synced)
                problems.append("\(Self.describe(row.transaction)) wasn't deleted: \(Self.reason(error)).")
            }
        }
    }

    private func update(_ row: TransactionSnapshot) async throws {
        do {
            let saved = try await api.updateTransaction(id: row.id.uuidString.lowercased(), TransactionMapper.updateBody(row.transaction))
            try storeIfUnchanged(sent: row, saved: saved)
        } catch let error as AppError where !Self.isFatal(error) {
            if error.httpStatus == 404 {
                try portfolio.remove(id: row.id)
                problems.append("\(Self.describe(row.transaction)) was deleted on another device.")
            } else {
                // Undo the edit: marked confirmed, so the pull replaces it with the server's version.
                try portfolio.setState(id: row.id, .synced)
                problems.append("\(Self.describe(row.transaction)) wasn't changed: \(Self.reason(error)).")
            }
        }
    }

    /// Stores the server's answer, unless the person changed the row again while it was on its way: then their
    /// newer change stays pending (and since the server now has the row, a create becomes an update).
    private func storeIfUnchanged(sent: TransactionSnapshot, saved: TransactionDTO) throws {
        guard let current = try portfolio.snapshot(id: sent.id) else { return } // deleted here meanwhile
        if current.changedAt == sent.changedAt {
            if let transaction = TransactionMapper.transaction(from: saved) {
                try portfolio.storeServerCopy(transaction)
            } else {
                try portfolio.setState(id: sent.id, .synced)
            }
        } else if current.syncState == .pendingCreate {
            try portfolio.setState(id: sent.id, .pendingUpdate)
        }
        // pendingUpdate / pendingDelete: sent next time.
    }

    /// Only the fields changed on this phone.
    private func pushSettings() async throws {
        let changed = book.dirtySettings
        guard !changed.isEmpty else { return }
        let sent = settings.current
        let patch = AccountSettingsPatchDTO(
            currency: changed.contains(.currency) ? sent.currency.code : nil,
            appearance: changed.contains(.appearance) ? sent.appearance.apiName : nil
        )
        do {
            _ = try await api.updateSettings(patch)
        } catch let error as AppError where !Self.isFatal(error) {
            problems.append("Your settings weren't saved to your account: \(Self.reason(error)).")
        }
        // Clear only what was sent and hasn't changed again since (a newer pick is sent next time).
        let current = settings.current
        book.dirtySettings = book.dirtySettings.filter { field in
            switch field {
            case .currency: current.currency != sent.currency
            case .appearance: current.appearance != sent.appearance
            }
        }
    }

    // MARK: 2. Pull

    private func pull() async throws {
        try watchlist.replaceSynced(with: try await api.watchlist().items)

        // Every page (200 a page; more than a few hundred transactions is rare, but real).
        var all: [TransactionDTO] = []
        var cursor: String?
        repeat {
            let page = try await api.transactions(cursor: cursor)
            all += page.items
            cursor = page.nextCursor
        } while cursor != nil
        try portfolio.replaceSynced(with: all.compactMap(TransactionMapper.transaction(from:)))

        let account = try await api.settings()
        if account.updatedAt != nil {
            // A field changed here while this sync ran keeps the newer local pick (sent next time).
            let dirty = book.dirtySettings
            settings.applyAccountSettings(
                currency: dirty.contains(.currency) ? nil : Currency.from(code: account.currency),
                appearance: dirty.contains(.appearance) ? nil : AppearanceMode(apiName: account.appearance)
            )
        }
    }

    // MARK: - Helpers

    /// The replay order: time, then coins coming in before coins going out, then id (the server's too).
    nonisolated static func replayOrder(_ a: Transaction, _ b: Transaction) -> Bool {
        if a.executedAt != b.executedAt { return a.executedAt < b.executedAt }
        if a.type.isInflow != b.type.isInflow { return a.type.isInflow }
        return a.id.uuidString.lowercased() < b.id.uuidString.lowercased()
    }

    /// Stops the whole sync: worth trying again later, or nobody to sync for.
    nonisolated static func isFatal(_ error: AppError) -> Bool {
        error.isTemporary || isSessionEnd(error)
    }

    nonisolated static func isSessionEnd(_ error: AppError) -> Bool {
        error == .sessionExpired || error.httpStatus == 401
    }

    /// The server's sentence without its full stop, for "… wasn't saved: <reason>." (never "..").
    nonisolated static func reason(_ error: AppError) -> String {
        var text = (error.errorDescription ?? "refused").trimmingCharacters(in: .whitespaces)
        while text.hasSuffix(".") { text.removeLast() }
        return text.isEmpty ? "refused" : text
    }

    /// "The sale of 0.5 bitcoin", for messages.
    nonisolated static func describe(_ transaction: Transaction) -> String {
        let noun = switch transaction.type {
        case .buy: "purchase"
        case .sell: "sale"
        case .transferIn: "transfer"
        }
        return "The \(noun) of \(Ledger.text(transaction.amount)) \(transaction.coinID)"
    }

    private func publishStatus() {
        statusSubject.send(SyncStatus(
            pendingChanges: watchlist.pendingCount() + portfolio.pendingCount() + book.dirtySettings.count,
            lastSyncedAt: book.lastSyncedAt,
            isSyncing: isSyncing,
            problem: book.problem
        ))
    }
}
