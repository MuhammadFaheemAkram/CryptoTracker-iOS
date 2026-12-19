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

/// A scripted server: each poll returns the next answer (the last one repeats), and counts the calls.
@MainActor
private final class ScriptedQuotes {
    var answers: [(seq: Int64, quotes: [String: Quote])]
    var failure: AppError?
    private(set) var calls = 0
    /// When set, a poll waits for `release()` before answering: lets a test overlap two polls.
    var holdNext = false
    private var held: CheckedContinuation<Void, Never>?

    init(_ answers: [(seq: Int64, quotes: [String: Quote])]) {
        self.answers = answers
    }

    func fetch() async throws -> (seq: Int64, quotes: [String: Quote]) {
        calls += 1
        if holdNext {
            holdNext = false
            await withCheckedContinuation { held = $0 }
        }
        if let failure { throw failure }
        let index = min(calls - 1, answers.count - 1)
        return answers[index]
    }

    func release() {
        held?.resume()
        held = nil
    }
}

/// The ticker is the app's only source of live prices, so its contract is pinned precisely: replay on
/// subscribe, one poll per pulse, never backwards, stay stopped when stopped (Phase 7A: it polls the API's
/// `/v1/market/quotes` instead of inventing prices).
///
/// No test here waits for a real timer. `tickPublisher` is injected, so a `PassthroughSubject` plays the part
/// of the clock, and `refresh()` runs one poll directly.
@Suite("Price ticker", .serialized)
@MainActor
struct PriceTickerTests {

    private func quote(_ price: Decimal, at seconds: TimeInterval = 10, id: String = "bitcoin") -> [String: Quote] {
        [id: Quote.fixture(coinID: id, price: price, updatedAt: Date(timeIntervalSince1970: seconds))]
    }

    private func ticker(
        seed: [String: Quote] = [:],
        interval: TickInterval = .standard,
        server: ScriptedQuotes,
        pulse: PassthroughSubject<Void, Never> = PassthroughSubject()
    ) -> PriceTicker {
        PriceTicker(
            seed: seed,
            interval: interval,
            fetch: { try await server.fetch() },
            tickPublisher: { _ in pulse.eraseToAnyPublisher() }
        )
    }

    // MARK: - Publishing

    @Test("Subscribing replays the current snapshot immediately")
    func replaysOnSubscribe() {
        // A CurrentValueSubject, not a PassthroughSubject: a screen appearing mid-session
        // must not wait for the next poll for its first price.
        let ticker = ticker(seed: quote(100), server: ScriptedQuotes([(1, [:])]))
        let probe = PublisherProbe(ticker.quotes)

        #expect(probe.count == 1)
        #expect(probe.last?["bitcoin"]?.price == 100)
    }

    @Test("Seeding publishes the catalogue's prices at once")
    func seedingPublishes() {
        let ticker = ticker(server: ScriptedQuotes([(1, [:])]))
        ticker.seed(TestMarket.quotes)
        #expect(ticker.snapshot.count == TestMarket.quotes.count)
    }

    @Test("A poll replaces the prices with the server's")
    func pollReplaces() async {
        let server = ScriptedQuotes([(5, quote(120, at: 20))])
        let ticker = ticker(seed: quote(100, at: 10), server: server)

        await ticker.refresh()

        #expect(ticker.snapshot["bitcoin"]?.price == 120)
        #expect(ticker.lastError == nil)
    }

    @Test("An answer with an older seq is dropped: prices never go backwards")
    func olderSeqDropped() {
        let ticker = ticker(server: ScriptedQuotes([(1, [:])]))
        ticker.apply(seq: 7, quotes: quote(120, at: 20))
        ticker.apply(seq: 6, quotes: quote(110, at: 30)) // arrived late

        #expect(ticker.snapshot["bitcoin"]?.price == 120)
    }

    @Test("A quote older than the one held is ignored, coin by coin")
    func olderQuoteIgnored() {
        let ticker = ticker(seed: quote(120, at: 20), server: ScriptedQuotes([(1, [:])]))
        // The catalogue (seed) is newer than what this poll says for bitcoin, but ethereum is new.
        var incoming = quote(100, at: 10)
        incoming["ethereum"] = Quote.fixture(coinID: "ethereum", price: 5, updatedAt: Date(timeIntervalSince1970: 15))
        ticker.apply(seq: 1, quotes: incoming)

        #expect(ticker.snapshot["bitcoin"]?.price == 120)
        #expect(ticker.snapshot["ethereum"]?.price == 5)
    }

    @Test("An answer that changes nothing doesn't republish")
    func unchangedNotRepublished() {
        let ticker = ticker(seed: quote(100, at: 10), server: ScriptedQuotes([(1, [:])]))
        let probe = PublisherProbe(ticker.quotes)

        ticker.apply(seq: 1, quotes: quote(100, at: 10))

        #expect(probe.count == 1)
    }

    @Test("A failed poll keeps the last prices and records the error")
    func failureKeepsPrices() async {
        let server = ScriptedQuotes([(1, [:])])
        server.failure = .network
        let ticker = ticker(seed: quote(100), server: server)

        await ticker.refresh()

        #expect(ticker.snapshot["bitcoin"]?.price == 100)
        #expect(ticker.lastError == .network)
    }

    @Test("The next successful poll clears the error")
    func successClearsError() async {
        let server = ScriptedQuotes([(1, quote(130, at: 30))])
        server.failure = .network
        let ticker = ticker(seed: quote(100), server: server)
        await ticker.refresh()

        server.failure = nil
        await ticker.refresh()

        #expect(ticker.lastError == nil)
        #expect(ticker.snapshot["bitcoin"]?.price == 130)
    }

    // MARK: - Lifecycle

    @Test("Starting polls at once, then once per pulse")
    func startPollsOnEachPulse() async {
        let pulse = PassthroughSubject<Void, Never>()
        let server = ScriptedQuotes([(1, quote(101, at: 11)), (2, quote(102, at: 12)), (3, quote(103, at: 13))])
        let ticker = ticker(seed: quote(100), server: server, pulse: pulse)

        ticker.start()
        #expect(await waitUntil { ticker.snapshot["bitcoin"]?.price == 101 })
        pulse.send()
        #expect(await waitUntil { ticker.snapshot["bitcoin"]?.price == 102 })
        pulse.send()
        #expect(await waitUntil { ticker.snapshot["bitcoin"]?.price == 103 })

        #expect(ticker.isRunning)
        #expect(server.calls == 3)
    }

    @Test("A pulse while a poll is on its way doesn't start a second one")
    func noOverlappingPolls() async {
        let pulse = PassthroughSubject<Void, Never>()
        let server = ScriptedQuotes([(1, quote(101, at: 11))])
        server.holdNext = true
        let ticker = ticker(server: server, pulse: pulse)

        ticker.start()                 // poll 1, held by the server
        #expect(await waitUntil { server.calls == 1 })
        pulse.send()
        pulse.send()                   // skipped: poll 1 is still in flight

        #expect(server.calls == 1)
        server.release()
        #expect(await waitUntil { ticker.snapshot["bitcoin"]?.price == 101 })
    }

    @Test("Stopping halts polling")
    func stopHaltsPolling() async {
        let pulse = PassthroughSubject<Void, Never>()
        let server = ScriptedQuotes([(1, quote(101, at: 11))])
        let ticker = ticker(server: server, pulse: pulse)

        ticker.start()
        #expect(await waitUntil { ticker.snapshot["bitcoin"] != nil })
        ticker.stop()
        pulse.send()
        pulse.send()

        #expect(!ticker.isRunning)
        #expect(server.calls == 1)
    }

    @Test("A paused interval refuses to start")
    func pausedIntervalDoesNotStart() {
        let pulse = PassthroughSubject<Void, Never>()
        let server = ScriptedQuotes([(1, quote(101))])
        let ticker = ticker(seed: quote(100), interval: .paused, server: server, pulse: pulse)

        ticker.start()
        pulse.send()

        #expect(!ticker.isRunning)
        #expect(server.calls == 0)
    }

    @Test("Changing the interval restarts a running ticker at the new cadence")
    func settingIntervalRestarts() {
        var requestedSeconds: [TimeInterval] = []
        let pulse = PassthroughSubject<Void, Never>()
        let server = ScriptedQuotes([(1, [:])])
        let ticker = PriceTicker(
            interval: .standard,
            fetch: { try await server.fetch() },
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
        let ticker = ticker(server: ScriptedQuotes([(1, [:])]))

        ticker.start()
        #expect(ticker.isRunning)

        ticker.setInterval(.paused)
        #expect(!ticker.isRunning)
    }
}
