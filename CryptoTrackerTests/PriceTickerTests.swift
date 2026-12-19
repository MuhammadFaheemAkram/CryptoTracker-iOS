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
        pulse: PassthroughSubject<Void, Never> = PassthroughSubject(),
        stream: FakeLiveStream = FakeLiveStream()
    ) -> PriceTicker {
        PriceTicker(
            seed: seed,
            interval: interval,
            stream: stream,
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

    // MARK: - Stream first, poll as the fallback (Phase 7B)

    private func batch(_ seq: Int64, _ price: String, at: String = "2026-12-19T10:00:05Z") -> StreamBatch {
        StreamBatch(
            seq: seq,
            quotes: [QuoteDTO(coinId: "bitcoin", price: price, change24hPct: 1, source: "test", updatedAt: at, stale: false)],
            isSnapshot: false
        )
    }

    @Test("Starting connects the stream at the interval's throttle, and doesn't poll")
    func startConnectsStream() {
        let stream = FakeLiveStream()
        let server = ScriptedQuotes([(1, quote(101))])
        let ticker = ticker(interval: .standard, server: server, stream: stream)

        ticker.start()
        stream.statusSubject.send(.live)

        #expect(stream.startCount == 1)
        #expect(stream.throttles.last == 2_000)
        #expect(ticker.isRunning)
        #expect(!ticker.isPolling)
        #expect(server.calls == 0)
    }

    @Test("A stream batch becomes prices")
    func batchApplied() {
        let stream = FakeLiveStream()
        let ticker = ticker(server: ScriptedQuotes([(1, [:])]), stream: stream)
        ticker.start()

        stream.send(batch(3, "65000.5"))

        #expect(ticker.snapshot["bitcoin"]?.price == Decimal(string: "65000.5"))
    }

    @Test("A batch numbered below one already applied (from either source) is dropped")
    func batchSeqGuard() {
        let stream = FakeLiveStream()
        let ticker = ticker(server: ScriptedQuotes([(1, [:])]), stream: stream)
        ticker.start()

        stream.send(batch(9, "200", at: "2026-12-19T10:00:09Z"))
        stream.send(batch(8, "150", at: "2026-12-19T10:00:10Z"))

        #expect(ticker.snapshot["bitcoin"]?.price == 200)
    }

    @Test("A quote that doesn't parse is skipped, not the batch")
    func badQuoteSkipped() {
        let stream = FakeLiveStream()
        let ticker = ticker(server: ScriptedQuotes([(1, [:])]), stream: stream)
        ticker.start()

        stream.send(StreamBatch(seq: 1, quotes: [
            QuoteDTO(coinId: "bitcoin", price: "not money", change24hPct: 1, source: nil, updatedAt: "2026-12-19T10:00:00Z", stale: false),
            QuoteDTO(coinId: "ethereum", price: "3000", change24hPct: 1, source: nil, updatedAt: "2026-12-19T10:00:00Z", stale: false),
        ], isSnapshot: true))

        #expect(ticker.snapshot["bitcoin"] == nil)
        #expect(ticker.snapshot["ethereum"]?.price == 3000)
    }

    @Test("The stream dropping starts the poll at once, then once per pulse")
    func reconnectingPolls() async {
        let stream = FakeLiveStream()
        let pulse = PassthroughSubject<Void, Never>()
        let server = ScriptedQuotes([(1, quote(101, at: 11)), (2, quote(102, at: 12))])
        let ticker = ticker(seed: quote(100), server: server, pulse: pulse, stream: stream)
        ticker.start()
        stream.statusSubject.send(.live)

        stream.statusSubject.send(.reconnecting)
        #expect(ticker.isPolling)
        #expect(await waitUntil { ticker.snapshot["bitcoin"]?.price == 101 })
        pulse.send()
        #expect(await waitUntil { ticker.snapshot["bitcoin"]?.price == 102 })
        #expect(server.calls == 2)
    }

    @Test("Back to Live stops the poll")
    func liveStopsPolling() async {
        let stream = FakeLiveStream()
        let pulse = PassthroughSubject<Void, Never>()
        let server = ScriptedQuotes([(1, quote(101, at: 11))])
        let ticker = ticker(server: server, pulse: pulse, stream: stream)
        ticker.start()
        stream.statusSubject.send(.reconnecting)
        #expect(await waitUntil { server.calls == 1 })

        stream.statusSubject.send(.live)
        pulse.send()
        pulse.send()

        #expect(!ticker.isPolling)
        #expect(server.calls == 1)
    }

    @Test("Gave up (the server said don't retry) keeps polling")
    func gaveUpPolls() async {
        let stream = FakeLiveStream()
        let server = ScriptedQuotes([(1, quote(101, at: 11))])
        let ticker = ticker(server: server, stream: stream)
        ticker.start()

        stream.statusSubject.send(.gaveUp)

        #expect(ticker.isPolling)
        #expect(ticker.currentLiveStatus == .delayed)
        #expect(await waitUntil { server.calls == 1 })
    }

    @Test("A pulse while a poll is on its way doesn't start a second one")
    func noOverlappingPolls() async {
        let stream = FakeLiveStream()
        let pulse = PassthroughSubject<Void, Never>()
        let server = ScriptedQuotes([(1, quote(101, at: 11))])
        server.holdNext = true
        let ticker = ticker(server: server, pulse: pulse, stream: stream)

        ticker.start()
        stream.statusSubject.send(.reconnecting) // poll 1, held by the server
        #expect(await waitUntil { server.calls == 1 })
        pulse.send()
        pulse.send()                              // skipped: poll 1 is still in flight

        #expect(server.calls == 1)
        server.release()
        #expect(await waitUntil { ticker.snapshot["bitcoin"]?.price == 101 })
    }

    @Test("Stopping closes the stream, halts polling and says Off")
    func stopHaltsEverything() async {
        let stream = FakeLiveStream()
        let pulse = PassthroughSubject<Void, Never>()
        let server = ScriptedQuotes([(1, quote(101, at: 11))])
        let ticker = ticker(server: server, pulse: pulse, stream: stream)
        ticker.start()
        stream.statusSubject.send(.reconnecting)
        #expect(await waitUntil { server.calls == 1 })

        ticker.stop()
        pulse.send()
        pulse.send()

        #expect(stream.stopCount == 1)
        #expect(!ticker.isRunning)
        #expect(!ticker.isPolling)
        #expect(ticker.currentLiveStatus == .off)
        #expect(server.calls == 1)
    }

    @Test("Paused keeps the stream (unsubscribed) and never polls, even while reconnecting")
    func pausedNeverPolls() {
        let stream = FakeLiveStream()
        let pulse = PassthroughSubject<Void, Never>()
        let server = ScriptedQuotes([(1, quote(101))])
        let ticker = ticker(seed: quote(100), interval: .paused, server: server, pulse: pulse, stream: stream)

        ticker.start()
        stream.statusSubject.send(.reconnecting)
        pulse.send()

        #expect(stream.startCount == 1)          // connected: alerts still arrive
        #expect(stream.throttles.last == .some(nil))
        #expect(!ticker.isRunning)
        #expect(!ticker.isPolling)
        #expect(server.calls == 0)
    }

    @Test("Changing the interval on screen re-subscribes and restarts the poll at the new cadence")
    func settingIntervalRestarts() {
        var requestedSeconds: [TimeInterval] = []
        let stream = FakeLiveStream()
        let pulse = PassthroughSubject<Void, Never>()
        let server = ScriptedQuotes([(1, [:])])
        let ticker = PriceTicker(
            interval: .standard,
            stream: stream,
            fetch: { try await server.fetch() },
            tickPublisher: { seconds in
                requestedSeconds.append(seconds)
                return pulse.eraseToAnyPublisher()
            }
        )

        ticker.start()
        stream.statusSubject.send(.reconnecting)
        ticker.setInterval(.fast)

        #expect(requestedSeconds == [2, 1])
        #expect(stream.throttles.last == 1_000)
        #expect(ticker.isRunning)
    }

    @Test("Setting the interval to Paused unsubscribes and stops the poll")
    func settingPausedStops() {
        let stream = FakeLiveStream()
        let ticker = ticker(server: ScriptedQuotes([(1, [:])]), stream: stream)

        ticker.start()
        stream.statusSubject.send(.reconnecting)
        #expect(ticker.isPolling)

        ticker.setInterval(.paused)
        #expect(stream.throttles.last == .some(nil))
        #expect(!ticker.isRunning)
        #expect(!ticker.isPolling)
    }

    @Test("Off screen, an interval change only remembers it: nothing is sent")
    func intervalOffScreen() {
        let stream = FakeLiveStream()
        let ticker = ticker(server: ScriptedQuotes([(1, [:])]), stream: stream)

        ticker.setInterval(.relaxed)

        #expect(stream.throttles.isEmpty)
        #expect(ticker.interval == .relaxed)
    }

    @Test("The chip follows the stream: Connecting, Live, Reconnecting")
    func liveStatusFollowsStream() {
        let stream = FakeLiveStream()
        let ticker = ticker(server: ScriptedQuotes([(1, [:])]), stream: stream)
        #expect(ticker.currentLiveStatus == .off)

        ticker.start()
        #expect(ticker.currentLiveStatus == .connecting)
        stream.statusSubject.send(.live)
        #expect(ticker.currentLiveStatus == .live)
        stream.statusSubject.send(.reconnecting)
        #expect(ticker.currentLiveStatus == .reconnecting)
    }

    @Test("The interval maps to the server's throttles; Paused to none")
    func throttleMapping() {
        #expect(PriceTicker.throttle(for: .fast) == 1_000)
        #expect(PriceTicker.throttle(for: .standard) == 2_000)
        #expect(PriceTicker.throttle(for: .relaxed) == 5_000)
        #expect(PriceTicker.throttle(for: .paused) == nil)
    }
}
