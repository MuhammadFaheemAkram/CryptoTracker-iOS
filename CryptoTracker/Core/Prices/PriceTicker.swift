//
//  PriceTicker.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation

/// The live market: real prices from the CryptoTracker API, as they move.
///
/// Until Phase 7A this class *invented* prices (a random walk around the seed); 7A asked the server on a timer
/// (`GET /v1/market/quotes`). Phase 7B takes them from the WebSocket (`MarketStream`): the server pushes what
/// moved, at most once per interval. Everything above this class (the direction flashes, the portfolio's
/// revaluation, the detail chart's live buffer) is unchanged, because it only ever saw "a dictionary of quotes,
/// published when it changes".
///
/// ### Two sources, one rule
/// - **The stream**, whenever it's up.
/// - **The 7A poll, as the fallback**, while the stream is reconnecting or the server asked it not to retry
///   (behind a proxy that blocks WebSockets, during a deploy). Same interval, so the market keeps moving and
///   the chip says "Reconnecting".
///
/// ### Never backwards
/// Both sources carry the server's `seq`, which only grows: a batch with a smaller `seq` than the last one
/// applied is dropped, so a late poll can't undo a fresher snapshot. And per coin, a quote older (`updatedAt`)
/// than the one held is ignored, so the catalogue's opening prices can't overwrite a newer live one either.
///
/// ### Paused
/// In the foreground the stream stays connected even when Paused: only the subscription stops. That's what
/// lets a price alert arrive in the app at once. The background closes the socket (push covers alerts there).
@MainActor
final class PriceTicker {

    /// One poll: the server's sequence number and its quotes by coin.
    typealias QuoteFetcher = @MainActor () async throws -> (seq: Int64, quotes: [String: Quote])

    /// Produces the fallback poll's pulse. Injected so tests advance time by hand rather than by sleeping.
    typealias TickPublisherFactory = @MainActor (_ seconds: TimeInterval) -> AnyPublisher<Void, Never>

    // MARK: - Streams

    private let subject: CurrentValueSubject<[String: Quote], Never>
    private let liveStatusSubject = CurrentValueSubject<LiveStatus, Never>(.off)

    /// The live market. Replays the current snapshot on subscribe, then emits whenever a price changes.
    var quotes: AnyPublisher<[String: Quote], Never> { subject.eraseToAnyPublisher() }

    /// The latest snapshot, for callers that need a value rather than a stream.
    var snapshot: [String: Quote] { subject.value }

    /// Phase 7B: "Live / Reconnecting / Delayed", for the Market's chip.
    var liveStatus: AnyPublisher<LiveStatus, Never> { liveStatusSubject.removeDuplicates().eraseToAnyPublisher() }
    var currentLiveStatus: LiveStatus { liveStatusSubject.value }

    // MARK: - State

    private let stream: LiveQuoteStream
    private let fetch: QuoteFetcher
    private let makeTickPublisher: TickPublisherFactory
    /// The fallback poll's timer: only while the stream can't deliver.
    private var fallbackTimer: AnyCancellable?
    private var statusSubscription: AnyCancellable?
    /// The poll on its way, if any. A tick while one is in flight is skipped: on a slow network the requests
    /// would otherwise pile up behind each other.
    private var inFlight: Task<Void, Never>?
    /// The highest `seq` applied so far, from either source.
    private var lastSeq: Int64 = .min

    private(set) var interval: TickInterval
    /// On screen. The stream is connected (or trying) exactly while this is true.
    private(set) var isForeground = false
    /// The last poll failed (offline, server down). Cleared by the next success. The screens keep showing the
    /// last prices; each quote's own `isStale` says when they're too old to call live.
    private(set) var lastError: AppError?

    /// Prices are flowing: on screen and not Paused (by the stream, or by the fallback poll).
    var isRunning: Bool { isForeground && interval.seconds != nil }

    /// Whether the fallback poll is running right now.
    var isPolling: Bool { fallbackTimer != nil }

    // MARK: - Init

    init(
        seed: [String: Quote] = [:],
        interval: TickInterval = .standard,
        stream: LiveQuoteStream,
        fetch: @escaping QuoteFetcher,
        tickPublisher: @escaping TickPublisherFactory = PriceTicker.timerTickPublisher
    ) {
        self.subject = CurrentValueSubject(seed)
        self.interval = interval
        self.stream = stream
        self.fetch = fetch
        self.makeTickPublisher = tickPublisher
    }

    /// The real pulse: a run-loop timer in `.common` mode, so ticks keep arriving while the user is scrolling.
    static let timerTickPublisher: TickPublisherFactory = { seconds in
        Timer.publish(every: seconds, on: .main, in: .common)
            .autoconnect()
            .map { _ in () }
            .eraseToAnyPublisher()
    }

    // MARK: - Seeding

    /// The catalogue's own prices (`GET /market/coins`): they start the screens at once, before the stream's
    /// snapshot. Merged, never newer-over-older (see "Never backwards").
    func seed(_ quotes: [String: Quote]) {
        publish(Self.merge(subject.value, with: quotes))
    }

    // MARK: - Lifecycle

    /// The Settings interval. On screen, only the subscription changes (one `subscribe` message, not a new
    /// socket), and a running fallback poll restarts at the new cadence.
    func setInterval(_ interval: TickInterval) {
        guard interval != self.interval else { return }
        self.interval = interval
        guard isForeground else { return }
        stream.setThrottle(Self.throttle(for: interval))
        updateFallback(restart: true)
    }

    /// The app is on screen: connect (or keep the connection), at the current interval.
    func start() {
        stream.setThrottle(Self.throttle(for: interval))
        guard !isForeground else { return }
        isForeground = true
        stream.start { [weak self] batch in self?.apply(batch) }
        statusSubscription = stream.status.sink { [weak self] _ in
            self?.updateFallback(restart: false)
            self?.updateLiveStatus()
        }
    }

    /// The app left the screen: close the socket, stop any polling. The last prices stay.
    func stop() {
        isForeground = false
        stream.stop()
        statusSubscription = nil
        stopFallback()
        liveStatusSubject.send(.off)
    }

    /// 1 / 2 / 5 s → the server's throttles; Paused → no subscription.
    nonisolated static func throttle(for interval: TickInterval) -> Int? {
        interval.seconds.map { Int($0 * 1_000) }
    }

    // MARK: - The fallback poll

    /// Polls exactly while: on screen, not Paused, and the stream can't deliver.
    private func updateFallback(restart: Bool) {
        let needed = isForeground && stream.currentStatus.needsFallback
        guard needed, let seconds = interval.seconds else {
            stopFallback()
            return
        }
        if fallbackTimer != nil && !restart { return }
        fallbackTimer = makeTickPublisher(seconds).sink { [weak self] _ in self?.tick() }
        tick() // at once: the stream just dropped, don't leave the screen a whole interval behind
    }

    private func stopFallback() {
        fallbackTimer?.cancel()
        fallbackTimer = nil
        inFlight?.cancel()
        inFlight = nil
    }

    /// One pulse: starts a poll unless one is already on its way.
    func tick() {
        guard inFlight == nil else { return }
        inFlight = Task { [weak self] in
            await self?.refresh()
            self?.inFlight = nil
        }
    }

    /// One poll, awaited. Internal so tests can run it directly, with no timer.
    func refresh() async {
        do {
            let answer = try await fetch()
            try Task.checkCancellation()
            apply(seq: answer.seq, quotes: answer.quotes)
            lastError = nil
        } catch is CancellationError {
            // Stopped (the stream came back, or the app went to the background): nothing to report.
        } catch {
            lastError = error as? AppError ?? .network
        }
    }

    // MARK: - Applying

    /// A batch from the stream.
    func apply(_ batch: StreamBatch) {
        var quotes: [String: Quote] = [:]
        for dto in batch.quotes {
            // A quote that doesn't parse is skipped, not the batch: one bad coin mustn't freeze the market.
            if let quote = try? CoinMapper.quote(from: dto) { quotes[quote.coinID] = quote }
        }
        apply(seq: batch.seq, quotes: quotes)
    }

    /// Applies one numbered batch, unless a newer one was already applied.
    func apply(seq: Int64, quotes: [String: Quote]) {
        guard seq >= lastSeq else { return }
        lastSeq = seq
        publish(Self.merge(subject.value, with: quotes))
    }

    private func publish(_ next: [String: Quote]) {
        guard next != subject.value else { return } // nothing moved: no frame for the screens to redraw
        subject.send(next)
        updateLiveStatus() // staleness is in the quotes, so the chip can change without the socket changing
    }

    private func updateLiveStatus() {
        guard isForeground else { return }
        liveStatusSubject.send(LiveStatus.of(stream.currentStatus, quotes: subject.value))
    }

    /// `incoming` over `current`, coin by coin, except where `current` is newer. Equal passes: the server
    /// re-sends a quote with `stale: true` and the same time.
    nonisolated static func merge(_ current: [String: Quote], with incoming: [String: Quote]) -> [String: Quote] {
        var next = current
        for (id, quote) in incoming {
            if let held = current[id], held.updatedAt > quote.updatedAt { continue }
            next[id] = quote
        }
        return next
    }
}
