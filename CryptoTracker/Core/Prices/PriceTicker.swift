//
//  PriceTicker.swift
//  CryptoTracker
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation

/// The simulated market — the single source of live truth in the app.
///
/// Everything that moves derives from this one publisher: the market list, the flashing
/// price cells, the coin-detail chart and the portfolio valuation. There is no second
/// place where a price can change.
///
/// ### Why a `CurrentValueSubject`
///
/// A late subscriber must not have to wait up to five seconds for its first price. A
/// `CurrentValueSubject` replays its current value on subscription, so any screen that
/// appears mid-session renders immediately and then keeps up. A `PassthroughSubject` would
/// give it an empty list until the next tick.
///
/// ### Why `@MainActor`
///
/// Combine predates `Sendable`: `CurrentValueSubject` and `AnyPublisher` carry no
/// concurrency annotations, so a nonisolated ticker would need `@unchecked Sendable` and a
/// lock. Isolating the whole stream to the main actor is both simpler and honest — this
/// publisher exists to drive UI at a one-to-five second cadence over a few dozen coins,
/// which is nothing. The expensive work (decoding, mapping) stays nonisolated behind
/// `MarketService`.
@MainActor
final class PriceTicker {

    /// The fractional change applied to one coin on one tick — `0.004` means +0.4 %.
    ///
    /// Injected rather than calling `Double.random` inline so tests can make the market
    /// move in a known direction instead of asserting on chance. It receives the coin's
    /// current quote so the default implementation can scale volatility per coin.
    typealias DriftGenerator = @MainActor (_ coinID: String, _ quote: Quote) -> Double

    /// Produces the pulse that drives ticks. Injected so tests advance time by hand rather
    /// than by sleeping.
    typealias TickPublisherFactory = @MainActor (_ seconds: TimeInterval) -> AnyPublisher<Void, Never>

    // MARK: - Stream

    private let subject: CurrentValueSubject<[String: Quote], Never>

    /// The live market. Replays the current snapshot on subscribe, then emits on each tick.
    var quotes: AnyPublisher<[String: Quote], Never> { subject.eraseToAnyPublisher() }

    /// The latest snapshot, for callers that need a value rather than a stream.
    var snapshot: [String: Quote] { subject.value }

    // MARK: - Simulation state

    /// The price each coin was seeded at. The random walk is pulled gently back toward it,
    /// so a long session drifts around a plausible number instead of wandering to zero.
    private var anchors: [String: Decimal] = [:]

    /// The price implied 24 hours ago, derived once from the seed's own 24h change.
    ///
    /// The 24h percentage is recomputed against this on every tick rather than accumulated.
    /// Adding each tick's drift to the running total looks right for a minute and then
    /// reports Bitcoin up 300 % — the error compounds because a percentage of a changing
    /// base is not additive.
    private var baselines: [String: Decimal] = [:]

    private var timer: AnyCancellable?
    private let drift: DriftGenerator
    private let makeTickPublisher: TickPublisherFactory
    private let reversionStrength: Double
    private let minimumPrice: Decimal

    private(set) var interval: TickInterval
    private(set) var isRunning = false

    // MARK: - Init

    init(
        seed: [String: Quote] = [:],
        interval: TickInterval = .standard,
        maximumDrift: Double = 0.005,
        reversionStrength: Double = 0.04,
        minimumPrice: Decimal = Decimal(string: "0.0001")!,
        drift: DriftGenerator? = nil,
        tickPublisher: @escaping TickPublisherFactory = PriceTicker.timerTickPublisher
    ) {
        self.subject = CurrentValueSubject(seed)
        self.interval = interval
        self.reversionStrength = reversionStrength
        self.minimumPrice = minimumPrice
        self.drift = drift ?? PriceTicker.randomDrift(maximum: maximumDrift)
        self.makeTickPublisher = tickPublisher
        applySeed(seed)
    }

    /// The shipping random walk.
    ///
    /// Volatility follows each coin's own 24h move rather than being one figure for the
    /// whole market. A stablecoin that shifted 0.01 % in a day must not swing half a
    /// percent every two seconds — a market where USDT visibly wobbles reads as broken to
    /// anyone who knows what a stablecoin is.
    static func randomDrift(maximum: Double) -> DriftGenerator {
        { _, quote in
            let volatility = min(max(abs(quote.change24hPct) / 3, 0.05), 1.5)
            return Double.random(in: -maximum...maximum) * volatility
        }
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

    /// Replaces the market with a freshly loaded seed and publishes it immediately.
    func seed(_ quotes: [String: Quote]) {
        applySeed(quotes)
        subject.send(quotes)
    }

    private func applySeed(_ quotes: [String: Quote]) {
        anchors = quotes.mapValues(\.price)
        baselines = quotes.compactMapValues { quote in
            // price = baseline × (1 + change/100)  ⟹  baseline = price ÷ (1 + change/100)
            let factor = 1 + quote.change24hPct / 100
            guard factor > 0 else { return quote.price }
            return quote.price / Decimal(factor)
        }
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

    /// Starts (or restarts) the market at the current interval. A paused interval stops it.
    func start() {
        guard let seconds = interval.seconds else {
            stop()
            return
        }

        timer = makeTickPublisher(seconds)
            .sink { [weak self] _ in self?.tick() }
        isRunning = true
    }

    func stop() {
        timer?.cancel()
        timer = nil
        isRunning = false
    }

    // MARK: - Simulation

    /// Advances the market by one step. Internal rather than private so tests can drive it
    /// directly, without a timer or a clock.
    func tick() {
        let current = subject.value
        guard !current.isEmpty else { return }

        var next: [String: Quote] = [:]
        next.reserveCapacity(current.count)
        let now = Date.now

        for (id, quote) in current {
            let price = nextPrice(for: id, from: quote)
            next[id] = Quote(
                coinID: id,
                price: price,
                change24hPct: change24h(for: id, price: price, fallback: quote.change24hPct),
                updatedAt: now
            )
        }

        subject.send(next)
    }

    private func nextPrice(for coinID: String, from quote: Quote) -> Decimal {
        let price = quote.price
        var change = drift(coinID, quote)

        // Gentle mean reversion toward the seeded price. Without it a pure random walk
        // has unbounded variance, and a session left running overnight shows coins at
        // absurd prices.
        if let anchor = anchors[coinID], anchor > 0 {
            let gap = ((anchor - price) / anchor).doubleValue
            change += gap * reversionStrength
        }

        let moved = price * Decimal(1 + change)
        return Swift.max(moved, minimumPrice)
    }

    private func change24h(for coinID: String, price: Decimal, fallback: Double) -> Double {
        guard let baseline = baselines[coinID], baseline > 0 else { return fallback }
        return ((price / baseline) - 1).doubleValue * 100
    }
}
