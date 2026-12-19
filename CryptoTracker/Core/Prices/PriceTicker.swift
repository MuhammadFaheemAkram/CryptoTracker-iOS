//
//  PriceTicker.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation

/// The live market: real prices from the CryptoTracker API, fetched at the person's tick interval.
///
/// Until Phase 7A this class *invented* prices (a random walk around the seed). Now it asks the server:
/// every tick is one `GET /v1/market/quotes`, and the answer replaces the snapshot. Everything above it (the
/// direction flashes, the portfolio's revaluation, the detail chart's live buffer) is unchanged, because it
/// only ever saw "a dictionary of quotes, published on a pulse".
///
/// ### Why polling, when the server has a WebSocket
/// A deliberate step, the same as on Android: 7A connects the app to the API with the fewest moving parts,
/// and 7B replaces this poll with the stream (`URLSessionWebSocketTask`). At 1 / 2 / 5 s for 32 coins the
/// poll is a few hundred bytes a tick; the stream wins on latency and on battery, not on correctness.
///
/// ### Never backwards
/// Two polls can overlap on a slow network, and the older answer can arrive second. Each answer carries the
/// server's `seq`, which only grows: an answer with a smaller `seq` than the last one applied is dropped. And
/// per coin, a quote older (`updatedAt`) than the one held is ignored, so the catalogue's opening prices can't
/// overwrite a newer polled one either.
@MainActor
final class PriceTicker {

    /// One poll: the server's sequence number and its quotes by coin.
    typealias QuoteFetcher = @MainActor () async throws -> (seq: Int64, quotes: [String: Quote])

    /// Produces the pulse that drives ticks. Injected so tests advance time by hand rather
    /// than by sleeping.
    typealias TickPublisherFactory = @MainActor (_ seconds: TimeInterval) -> AnyPublisher<Void, Never>

    // MARK: - Stream

    private let subject: CurrentValueSubject<[String: Quote], Never>

    /// The live market. Replays the current snapshot on subscribe, then emits on each successful poll.
    var quotes: AnyPublisher<[String: Quote], Never> { subject.eraseToAnyPublisher() }

    /// The latest snapshot, for callers that need a value rather than a stream.
    var snapshot: [String: Quote] { subject.value }

    // MARK: - State

    private let fetch: QuoteFetcher
    private let makeTickPublisher: TickPublisherFactory
    private var timer: AnyCancellable?
    /// The poll on its way, if any. A tick while one is in flight is skipped: on a slow network the
    /// requests would otherwise pile up behind each other.
    private var inFlight: Task<Void, Never>?
    /// The highest `seq` applied so far.
    private var lastSeq: Int64 = .min

    private(set) var interval: TickInterval
    private(set) var isRunning = false
    /// The last poll failed (offline, server down). Cleared by the next success. The screens keep showing
    /// the last prices; each quote's own `isStale` says when they're too old to call live.
    private(set) var lastError: AppError?

    // MARK: - Init

    init(
        seed: [String: Quote] = [:],
        interval: TickInterval = .standard,
        fetch: @escaping QuoteFetcher,
        tickPublisher: @escaping TickPublisherFactory = PriceTicker.timerTickPublisher
    ) {
        self.subject = CurrentValueSubject(seed)
        self.interval = interval
        self.fetch = fetch
        self.makeTickPublisher = tickPublisher
    }

    /// The real pulse: a run-loop timer in `.common` mode, so ticks keep arriving while
    /// the user is scrolling the market list.
    static let timerTickPublisher: TickPublisherFactory = { seconds in
        Timer.publish(every: seconds, on: .main, in: .common)
            .autoconnect()
            .map { _ in () }
            .eraseToAnyPublisher()
    }

    // MARK: - Seeding

    /// The catalogue's own prices (`GET /market/coins`): they start the screens at once, before the first
    /// poll. Merged, never newer-over-older (see "Never backwards").
    func seed(_ quotes: [String: Quote]) {
        subject.send(Self.merge(subject.value, with: quotes))
    }

    // MARK: - Lifecycle

    func setInterval(_ interval: TickInterval) {
        guard interval != self.interval else { return }
        self.interval = interval
        // Restarting is what makes the Settings picker take effect on the next tick rather
        // than at the end of the previous schedule.
        if isRunning || interval == .paused {
            start()
        }
    }

    /// Starts (or restarts) polling at the current interval, with one poll right away: coming back to the app
    /// shows today's prices at once, not after the first interval. A paused interval stops it.
    func start() {
        guard let seconds = interval.seconds else {
            stop()
            return
        }
        timer = makeTickPublisher(seconds)
            .sink { [weak self] _ in self?.tick() }
        isRunning = true
        tick()
    }

    func stop() {
        timer?.cancel()
        timer = nil
        inFlight?.cancel()
        inFlight = nil
        isRunning = false
    }

    // MARK: - Polling

    /// One pulse: starts a poll unless one is already on its way.
    func tick() {
        guard inFlight == nil else { return }
        inFlight = Task { [weak self] in
            await self?.refresh()
            self?.inFlight = nil
        }
    }

    /// One poll, awaited. Internal so tests (and pull-to-refresh) can run it directly, with no timer.
    func refresh() async {
        do {
            let answer = try await fetch()
            try Task.checkCancellation()
            apply(seq: answer.seq, quotes: answer.quotes)
            lastError = nil
        } catch is CancellationError {
            // Stopped (the app went to the background): nothing to report.
        } catch {
            lastError = error as? AppError ?? .network
        }
    }

    /// Applies one answer, unless a newer one was already applied.
    func apply(seq: Int64, quotes: [String: Quote]) {
        guard seq >= lastSeq else { return }
        lastSeq = seq
        let merged = Self.merge(subject.value, with: quotes)
        guard merged != subject.value else { return } // nothing moved: no frame for the screens to redraw
        subject.send(merged)
    }

    /// `incoming` over `current`, coin by coin, except where `current` is newer.
    nonisolated static func merge(_ current: [String: Quote], with incoming: [String: Quote]) -> [String: Quote] {
        var next = current
        for (id, quote) in incoming {
            if let held = current[id], held.updatedAt > quote.updatedAt { continue }
            next[id] = quote
        }
        return next
    }
}
