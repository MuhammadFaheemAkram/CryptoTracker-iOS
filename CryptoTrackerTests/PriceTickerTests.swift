//
//  PriceTickerTests.swift
//  CryptoTrackerTests
//
//  Created by BitFuse on 16/08/2026.
//

import Combine
import Foundation
import Testing
@testable import CryptoTracker

/// Plays back a scripted list of drifts, then zero — so a test can say "move it hard once,
/// then leave it alone" without reaching for randomness.
@MainActor
private final class DriftSequence {
    private var values: [Double]
    private var index = 0

    init(_ values: [Double]) { self.values = values }

    func next() -> Double {
        defer { index += 1 }
        return index < values.count ? values[index] : 0
    }
}

/// The ticker is the app's only source of live truth, so its contract is worth pinning
/// precisely: replay on subscribe, move on tick, stay stopped when stopped.
///
/// No test here waits for a real timer. `tickPublisher` is injected, so a `PassthroughSubject`
/// plays the part of the clock and the suite runs in milliseconds.
@Suite("Price ticker", .serialized)
@MainActor
struct PriceTickerTests {

    private func seed(
        price: Decimal = 100,
        change: Double = 0,
        id: String = "bitcoin"
    ) -> [String: Quote] {
        [id: Quote.fixture(coinID: id, price: price, change24hPct: change)]
    }

    // MARK: - Publishing

    @Test("Subscribing replays the current snapshot immediately")
    func replaysOnSubscribe() async {
        // A CurrentValueSubject, not a PassthroughSubject: a screen appearing mid-session
        // must not wait up to five seconds for its first price.
        let ticker = PriceTicker(seed: seed(price: 100))
        let probe = PublisherProbe(ticker.quotes)

        #expect(probe.count == 1)
        #expect(probe.last?["bitcoin"]?.price == 100)
    }

    @Test("Seeding republishes the new market")
    func seedingRepublishes() {
        let ticker = PriceTicker(seed: [:])
        let probe = PublisherProbe(ticker.quotes)

        ticker.seed(seed(price: 250))

        #expect(probe.count == 2)
        #expect(probe.last?["bitcoin"]?.price == 250)
    }

    @Test("An empty market does not emit on tick")
    func emptyMarketDoesNotEmit() {
        let ticker = PriceTicker(seed: [:])
        let probe = PublisherProbe(ticker.quotes)

        ticker.tick()

        #expect(probe.count == 1)   // just the initial replay
    }

    // MARK: - The walk

    @Test("A tick moves the price by the drift and stamps the time")
    func tickMovesPrice() {
        let ticker = PriceTicker(
            seed: seed(price: 100),
            drift: { _, _ in 0.10 }
        )
        let before = ticker.snapshot["bitcoin"]!

        ticker.tick()

        let after = ticker.snapshot["bitcoin"]!
        #expect(after.price == 110)
        #expect(after.updatedAt > before.updatedAt)
    }

    @Test("Prices are clamped above zero however hard they fall")
    func pricesNeverReachZero() {
        let ticker = PriceTicker(
            seed: seed(price: 100),
            reversionStrength: 0,
            drift: { _, _ in -0.99 }
        )

        for _ in 0..<50 { ticker.tick() }

        #expect(ticker.snapshot["bitcoin"]!.price >= Decimal(string: "0.0001")!)
    }

    @Test("Mean reversion pulls a stretched price back toward its anchor")
    func meanReversionPullsBack() {
        // A pure random walk has unbounded variance: a session left running overnight ends
        // up showing coins at absurd prices. Reversion is what keeps the simulation
        // plausible — pushed away once, the price drifts back rather than staying there.
        let drifts = DriftSequence([0.5, 0, 0])
        let ticker = PriceTicker(
            seed: seed(price: 100),
            reversionStrength: 0.5,
            drift: { _, _ in drifts.next() }
        )

        ticker.tick()                                   // +50 % → 150
        let peak = ticker.snapshot["bitcoin"]!.price
        ticker.tick()                                   // no drift; reversion pulls down
        let settled = ticker.snapshot["bitcoin"]!.price

        #expect(peak == 150)
        #expect(settled < peak)
        #expect(settled > 100)                          // pulled back, not snapped back
    }

    // MARK: - 24h change

    @Test("24h change is recomputed from the baseline, never accumulated")
    func change24hUsesBaseline() {
        // Seeded at 100 with +10 %, so the implied price 24h ago is 100 ÷ 1.1 ≈ 90.91.
        // After a +10 % tick the price is 110, which is 21 % above that baseline — not the
        // 20 % that adding drifts to the running total would report.
        let ticker = PriceTicker(
            seed: seed(price: 100, change: 10),
            reversionStrength: 0,
            drift: { _, _ in 0.10 }
        )

        ticker.tick()

        let change = ticker.snapshot["bitcoin"]!.change24hPct
        #expect(abs(change - 21) < 0.001)
    }

    @Test("Repeated ticks do not let the 24h figure run away")
    func change24hDoesNotCompoundIncorrectly() {
        let ticker = PriceTicker(
            seed: seed(price: 100, change: 0),
            reversionStrength: 0,
            drift: { _, _ in 0.01 }
        )

        for _ in 0..<10 { ticker.tick() }

        // Baseline is 100 (seeded at 0 % change); ten +1 % ticks compound to 110.46…
        let quote = ticker.snapshot["bitcoin"]!
        let expected = (quote.price.doubleValue / 100 - 1) * 100
        #expect(abs(quote.change24hPct - expected) < 0.001)
    }

    @Test("A flat market keeps its seeded 24h change")
    func flatMarketKeepsChange() {
        let ticker = PriceTicker(
            seed: seed(price: 100, change: 2.5),
            reversionStrength: 0,
            drift: { _, _ in 0 }
        )

        ticker.tick()

        #expect(abs(ticker.snapshot["bitcoin"]!.change24hPct - 2.5) < 0.001)
    }

    // MARK: - Lifecycle

    @Test("Starting subscribes to the tick pulse and emits on each one")
    func startEmitsOnEachPulse() {
        let pulse = PassthroughSubject<Void, Never>()
        let ticker = PriceTicker(
            seed: seed(price: 100),
            drift: { _, _ in 0.01 },
            tickPublisher: { _ in pulse.eraseToAnyPublisher() }
        )
        let probe = PublisherProbe(ticker.quotes)

        ticker.start()
        pulse.send()
        pulse.send()

        #expect(ticker.isRunning)
        #expect(probe.count == 3)   // initial replay + two ticks
    }

    @Test("Stopping halts emissions")
    func stopHaltsEmissions() {
        let pulse = PassthroughSubject<Void, Never>()
        let ticker = PriceTicker(
            seed: seed(price: 100),
            drift: { _, _ in 0.01 },
            tickPublisher: { _ in pulse.eraseToAnyPublisher() }
        )
        let probe = PublisherProbe(ticker.quotes)

        ticker.start()
        pulse.send()
        ticker.stop()
        pulse.send()
        pulse.send()

        #expect(!ticker.isRunning)
        #expect(probe.count == 2)   // initial replay + the one tick before stopping
    }

    @Test("A paused interval refuses to start")
    func pausedIntervalDoesNotStart() {
        let pulse = PassthroughSubject<Void, Never>()
        let ticker = PriceTicker(
            seed: seed(price: 100),
            interval: .paused,
            tickPublisher: { _ in pulse.eraseToAnyPublisher() }
        )
        let probe = PublisherProbe(ticker.quotes)

        ticker.start()
        pulse.send()

        #expect(!ticker.isRunning)
        #expect(probe.count == 1)
    }

    @Test("Changing the interval restarts a running ticker at the new cadence")
    func settingIntervalRestarts() {
        var requestedSeconds: [TimeInterval] = []
        let pulse = PassthroughSubject<Void, Never>()
        let ticker = PriceTicker(
            seed: seed(price: 100),
            interval: .standard,
            tickPublisher: { seconds in
                requestedSeconds.append(seconds)
                return pulse.eraseToAnyPublisher()
            }
        )

        ticker.start()
        ticker.setInterval(.fast)

        #expect(requestedSeconds == [2, 1])
        #expect(ticker.isRunning)
    }

    @Test("Setting the interval to paused stops a running ticker")
    func settingPausedStops() {
        let pulse = PassthroughSubject<Void, Never>()
        let ticker = PriceTicker(
            seed: seed(price: 100),
            tickPublisher: { _ in pulse.eraseToAnyPublisher() }
        )

        ticker.start()
        #expect(ticker.isRunning)

        ticker.setInterval(.paused)
        #expect(!ticker.isRunning)
    }

    @Test("Every coin moves on a tick, not just the first")
    func everyCoinMoves() {
        let ticker = PriceTicker(seed: TestMarket.quotes, drift: { _, _ in 0.10 })
        let before = ticker.snapshot

        ticker.tick()

        for (id, quote) in ticker.snapshot {
            #expect(quote.price > before[id]!.price, "\(id) did not move")
        }
    }
}
