//
//  MarketStreamTests.swift
//  CryptoTrackerTests
//
//  Phase 7B: the live market over a WebSocket.
//

import Combine
import Foundation
import Testing
@testable import CryptoTracker

// MARK: - Messages

/// The frames, against the API's own fixtures (tests/fixtures/contract, copied as they are). The server's tests
/// write these files; if the server changes a frame, these tests fail on the phone's side too.
@Suite("Stream messages")
struct StreamMessagesTests {

    private func fixture(_ name: String) throws -> String {
        String(decoding: try testResource(name), as: UTF8.self)
    }

    @Test("hello: the heartbeat and the throttles the server offers")
    func hello() throws {
        let message = ServerMessage.decode(try fixture("stream_hello_v1"))
        #expect(message == .hello(heartbeatMs: 15_000, throttleOptionsMs: [1_000, 2_000, 5_000]))
    }

    @Test("snapshot and quotes: numbered, money as text")
    func quotes() throws {
        guard case .snapshot(let seq, let quotes) = ServerMessage.decode(try fixture("stream_snapshot_v1")) else {
            Issue.record("not a snapshot"); return
        }
        #expect(seq == 1)
        #expect(quotes.map(\.coinId) == ["bitcoin", "ethereum"])
        #expect(quotes.first?.price == "100")

        guard case .quotes = ServerMessage.decode(try fixture("stream_quotes_v1")) else {
            Issue.record("not quotes"); return
        }
    }

    @Test("closing: the reason and the wait the server chose")
    func closing() throws {
        #expect(ServerMessage.decode(try fixture("stream_closing_v1")) == .closing(reason: "server_restart", retryMs: 4_321))
        #expect(ServerMessage.decode(Frames.closing(retryMs: nil)) == .closing(reason: "restart", retryMs: nil))
    }

    @Test("alert: the notification, ready to show")
    func alert() throws {
        guard case .alert(let notification) = ServerMessage.decode(try fixture("stream_alert_v1")) else {
            Issue.record("not an alert"); return
        }
        #expect(notification.coinId == "bitcoin")
        #expect(notification.title == "Bitcoin above €65,000")
        #expect(notification.data?.target == "65000")
        #expect(notification.readAt == nil)
    }

    @Test("heartbeat, authed, error and pong decode")
    func theRest() throws {
        #expect(ServerMessage.decode(try fixture("stream_heartbeat_v1")) == .heartbeat)
        #expect(ServerMessage.decode(try fixture("stream_pong_v1")) == .pong)
        guard case .authed = ServerMessage.decode(try fixture("stream_authed_v1")) else {
            Issue.record("not authed"); return
        }
        guard case .error(let code, _) = ServerMessage.decode(try fixture("stream_error_v1")) else {
            Issue.record("not an error"); return
        }
        #expect(code == "unknown_coins")
    }

    @Test("A type this app doesn't know is kept as unknown, not an error; a broken frame is nil")
    func unknownAndBroken() {
        #expect(ServerMessage.decode(#"{"type":"news","x":1}"#) == .unknown("news"))
        #expect(ServerMessage.decode("not json") == nil)
        #expect(ServerMessage.decode(#"{"type":"snapshot","seq":"one"}"#) == nil)
    }

    @Test("What the phone sends: subscribe, unsubscribe, auth with a token or an explicit null")
    func clientMessages() {
        #expect(ClientMessage.subscribeAll(throttleMs: 2_000) == #"{"coins":"all","throttleMs":2000,"type":"subscribe"}"#)
        #expect(ClientMessage.unsubscribe() == #"{"type":"unsubscribe"}"#)
        #expect(ClientMessage.auth(token: "tok") == #"{"token":"tok","type":"auth"}"#)
        #expect(ClientMessage.auth(token: nil) == #"{"token":null,"type":"auth"}"#)
    }

    @Test("The socket address: http → ws, https → wss, under /v1/ws")
    func streamURL() {
        #expect(URLSessionStreamConnector.streamURL(from: URL(string: "http://localhost:8096/v1/")!).absoluteString == "ws://localhost:8096/v1/ws")
        #expect(URLSessionStreamConnector.streamURL(from: URL(string: "https://api.example.com/v1/")!).absoluteString == "wss://api.example.com/v1/ws")
    }
}

// MARK: - The connection

/// The connection's rules, on a fake network and a clock that only moves when told. No test waits for real
/// time: a 30 s heartbeat or a 30 s backoff is one `advance`.
@Suite("Market stream", .serialized)
@MainActor
struct MarketStreamTests {

    private struct Harness {
        let stream: MarketStream
        let connector: FakeConnector
        let clock: ManualClock
        let session: AuthSession
        let refresher: FakeRefresher
        let batches: BatchBox
    }

    @MainActor
    final class BatchBox {
        var items: [StreamBatch] = []
    }

    private func harness(signedIn: Bool = false, throttle: Int? = 2_000, jitter: @escaping (Int) -> Int = { _ in 0 }) -> Harness {
        let connector = FakeConnector()
        let clock = ManualClock()
        let session = makeSession(signedIn: signedIn)
        let refresher = FakeRefresher()
        let stream = MarketStream(connector: connector, session: session, refresher: refresher, clock: clock, random: jitter)
        let box = BatchBox()
        stream.setThrottle(throttle)
        stream.start { box.items.append($0) }
        return Harness(stream: stream, connector: connector, clock: clock, session: session, refresher: refresher, batches: box)
    }

    /// Opens the latest socket and says hello: the connection is up.
    private func connect(_ h: Harness, socketIndex: Int = 0) async -> FakeSocket? {
        guard await waitUntil({ h.connector.sockets.count > socketIndex }) else { return nil }
        let socket = h.connector.sockets[socketIndex]
        socket.open()
        socket.receive(Frames.hello())
        return socket
    }

    @Test("Starting connects; after the hello it subscribes at the throttle")
    func subscribesAfterHello() async throws {
        let h = harness()
        #expect(await waitUntil { h.stream.currentStatus == .connecting })
        let socket = try #require(await connect(h))

        #expect(await waitUntil { socket.sentSummary == ["subscribe 2000"] })
    }

    @Test("Nothing is sent before the hello")
    func silentBeforeHello() async throws {
        let h = harness(signedIn: true)
        #expect(await waitUntil { h.connector.last != nil })
        let socket = try #require(h.connector.last)
        socket.open()
        h.stream.setThrottle(1_000)
        try await Task.sleep(for: .milliseconds(20))

        #expect(socket.sent.isEmpty)
    }

    @Test("The snapshot makes it Live and its prices reach the ticker")
    func snapshotGoesLive() async throws {
        let h = harness()
        let socket = try #require(await connect(h))

        socket.receive(Frames.snapshot(seq: 4, price: "65000"))

        #expect(await waitUntil { h.stream.currentStatus == .live })
        #expect(h.batches.items.first?.seq == 4)
        #expect(h.batches.items.first?.isSnapshot == true)
        socket.receive(Frames.quotes(seq: 5, price: "65100"))
        #expect(await waitUntil { h.batches.items.count == 2 })
        #expect(h.batches.items.last?.isSnapshot == false)
    }

    @Test("Signed in, the token follows the subscription")
    func signedInSendsToken() async throws {
        let h = harness(signedIn: true)
        let socket = try #require(await connect(h))

        #expect(await waitUntil { socket.sentSummary == ["subscribe 2000", "auth tok-1"] })
    }

    @Test("Signing in and out while connected: auth with the token, then auth null")
    func tokenChanges() async throws {
        let h = harness()
        let socket = try #require(await connect(h))
        #expect(await waitUntil { socket.sentSummary == ["subscribe 2000"] })

        h.session.beginSignIn(AuthTokens(accessToken: "tok-9", refreshToken: "r"))
        h.session.setAccount(Account(id: "u", email: "a@b.c", name: "A"))
        #expect(await waitUntil { socket.sentSummary.last == "auth tok-9" })

        h.session.signOut()
        #expect(await waitUntil { socket.sentSummary.last == "auth nil" })
        #expect(socket.sentSummary.filter { $0.hasPrefix("auth") }.count == 2)
    }

    @Test("Paused from the start: connected, nothing subscribed, status Paused")
    func pausedFromStart() async throws {
        let h = harness(throttle: nil)
        let socket = try #require(await connect(h))

        #expect(await waitUntil { h.stream.currentStatus == .paused })
        #expect(socket.sentSummary.isEmpty)
    }

    @Test("A throttle change sends one subscribe; the same value again sends nothing; Paused unsubscribes")
    func throttleChanges() async throws {
        let h = harness()
        let socket = try #require(await connect(h))
        #expect(await waitUntil { socket.sentSummary == ["subscribe 2000"] })

        h.stream.setThrottle(1_000)
        h.stream.setThrottle(1_000)
        #expect(socket.sentSummary == ["subscribe 2000", "subscribe 1000"])

        h.stream.setThrottle(nil)
        #expect(socket.sentSummary.last == "unsubscribe")
        #expect(h.stream.currentStatus == .paused)
    }

    @Test("A throttle the server doesn't offer becomes the closest one it does")
    func nearestThrottle() async throws {
        let h = harness(throttle: 4_000)
        let socket = try #require(await connect(h))
        #expect(await waitUntil { socket.sentSummary == ["subscribe 5000"] })
    }

    @Test("A drop with no closing waits the backoff, reconnects, and sends everything again")
    func dropReconnects() async throws {
        let h = harness(signedIn: true)
        let first = try #require(await connect(h))
        #expect(await waitUntil { first.sentSummary.count == 2 })

        first.drop()
        #expect(await waitUntil { h.stream.currentStatus == .reconnecting })
        // The connection was up (hello), so the backoff starts again from the first step: 1 s, half fixed.
        #expect(await waitUntil { h.clock.pendingDelays == [.milliseconds(500)] })
        h.clock.advance(by: .milliseconds(500))

        let second = try #require(await connect(h, socketIndex: 1))
        #expect(await waitUntil { second.sentSummary == ["subscribe 2000", "auth tok-1"] })
    }

    @Test("Backoff: 1 s, 2 s, 4 s … capped at 30 s, half of each step random")
    func backoffSteps() {
        let full = MarketStream(connector: FakeConnector(), session: makeSession(signedIn: false), refresher: FakeRefresher(), clock: ManualClock(), random: { $0 })
        #expect(full.backoff(failures: 0) == .milliseconds(1_000))
        #expect(full.backoff(failures: 1) == .milliseconds(2_000))
        #expect(full.backoff(failures: 4) == .milliseconds(16_000))
        #expect(full.backoff(failures: 5) == .milliseconds(30_000))
        #expect(full.backoff(failures: 40) == .milliseconds(30_000))

        let none = MarketStream(connector: FakeConnector(), session: makeSession(signedIn: false), refresher: FakeRefresher(), clock: ManualClock(), random: { _ in 0 })
        #expect(none.backoff(failures: 0) == .milliseconds(500)) // never zero
    }

    @Test("Failures that never reached a hello grow the wait")
    func failuresGrow() async throws {
        let h = harness()
        #expect(await waitUntil { h.connector.sockets.count == 1 })
        h.connector.sockets[0].drop()
        #expect(await waitUntil { h.clock.pendingDelays == [.milliseconds(500)] })
        h.clock.advance(by: .milliseconds(500))

        #expect(await waitUntil { h.connector.sockets.count == 2 })
        h.connector.sockets[1].drop()
        #expect(await waitUntil { h.clock.pendingDelays == [.milliseconds(1_000)] })
    }

    @Test("closing with retryMs: the server's wait, not the backoff")
    func closingWait() async throws {
        let h = harness()
        let socket = try #require(await connect(h))
        socket.receive(Frames.closing(retryMs: 4_321))
        socket.drop(code: 1012)

        #expect(await waitUntil { h.clock.pendingDelays == [.milliseconds(4_321)] })
    }

    @Test("closing with retryMs null: give up, no reconnect loop")
    func closingNull() async throws {
        let h = harness()
        let socket = try #require(await connect(h))
        socket.receive(Frames.closing(retryMs: nil))
        socket.drop(code: 1008)

        #expect(await waitUntil { h.stream.currentStatus == .gaveUp })
        try await Task.sleep(for: .milliseconds(20))
        #expect(h.clock.sleeperCount == 0)
        #expect(h.connector.sockets.count == 1)
    }

    @Test("Silence for twice the heartbeat drops the socket; any frame resets the count")
    func silenceIsDeath() async throws {
        let h = harness()
        let socket = try #require(await connect(h))
        #expect(await waitUntil { socket.sentSummary.count == 1 })
        #expect(await waitUntil { h.clock.pendingDelays == [.seconds(30)] })

        h.clock.advance(by: .seconds(29))
        socket.receive(Frames.heartbeat) // alive: count again from here
        #expect(await waitUntil { h.clock.pendingDelays == [.seconds(30)] })
        h.clock.advance(by: .seconds(29))
        #expect(!socket.cancelled)

        h.clock.advance(by: .seconds(1))
        #expect(await waitUntil { socket.cancelled })
        #expect(await waitUntil { h.stream.currentStatus == .reconnecting })
    }

    @Test("The phone's own sends don't keep a silent socket alive")
    func ownSendsDontCount() async throws {
        let h = harness()
        let socket = try #require(await connect(h))
        #expect(await waitUntil { h.clock.pendingDelays == [.seconds(30)] })

        h.clock.advance(by: .seconds(20))
        h.stream.setThrottle(5_000)   // a send, not a frame from the server
        h.clock.advance(by: .seconds(10))

        #expect(await waitUntil { socket.cancelled })
    }

    @Test("Stopping closes the socket politely and says Off; no reconnect")
    func stopCloses() async throws {
        let h = harness()
        let socket = try #require(await connect(h))
        #expect(await waitUntil { socket.sentSummary.count == 1 })

        h.stream.stop()

        #expect(h.stream.currentStatus == .off)
        #expect(await waitUntil { socket.closedPolitely })
        try await Task.sleep(for: .milliseconds(20))
        #expect(h.connector.sockets.count == 1)
    }

    @Test("An alert frame is published, every one of them")
    func alertsPublished() async throws {
        let h = harness(signedIn: true)
        let probe = PublisherProbe(h.stream.alerts)
        let socket = try #require(await connect(h))

        socket.receive(Frames.alert(id: "n-1"))
        socket.receive(Frames.alert(id: "n-2"))

        #expect(await waitUntil { probe.count == 2 })
        #expect(probe.values.map(\.id) == ["n-1", "n-2"])
    }

    @Test("auth_expired asks for a fresh token (the REST calls' refresh)")
    func authExpiredRefreshes() async throws {
        let h = harness(signedIn: true)
        let socket = try #require(await connect(h))
        #expect(await waitUntil { socket.sentSummary.count == 2 })

        socket.receive(Frames.authExpired)

        #expect(await waitUntil { h.refresher.rejected == ["tok-1"] })
    }

    @Test("A broken frame is ignored; the connection stays")
    func brokenFrameIgnored() async throws {
        let h = harness()
        let socket = try #require(await connect(h))
        socket.receive("{{{")
        socket.receive(Frames.snapshot(seq: 1))

        #expect(await waitUntil { h.stream.currentStatus == .live })
        #expect(!socket.cancelled)
    }
}

// MARK: - The chip

@Suite("Live status")
struct LiveStatusTests {

    private func quotes(stale: Int, fresh: Int) -> [String: Quote] {
        var result: [String: Quote] = [:]
        for index in 0..<stale {
            var quote = Quote.fixture(coinID: "s\(index)")
            quote.isStale = true
            result[quote.coinID] = quote
        }
        for index in 0..<fresh {
            result["f\(index)"] = Quote.fixture(coinID: "f\(index)")
        }
        return result
    }

    @Test("Live becomes Delayed when more than half the prices are stale")
    func mostlyStale() {
        #expect(LiveStatus.of(.live, quotes: quotes(stale: 3, fresh: 2)) == .delayed)
        #expect(LiveStatus.of(.live, quotes: quotes(stale: 2, fresh: 2)) == .live)
        #expect(LiveStatus.of(.live, quotes: [:]) == .live)
    }

    @Test("Each stream state has its chip; gave up shows Delayed")
    func mapping() {
        #expect(LiveStatus.of(.off, quotes: [:]) == .off)
        #expect(LiveStatus.of(.connecting, quotes: [:]) == .connecting)
        #expect(LiveStatus.of(.paused, quotes: quotes(stale: 5, fresh: 0)) == .paused)
        #expect(LiveStatus.of(.reconnecting, quotes: [:]) == .reconnecting)
        #expect(LiveStatus.of(.gaveUp, quotes: [:]) == .delayed)
    }

    @Test("Titles read as the chip shows them")
    func titles() {
        #expect(LiveStatus.live.title == "Live")
        #expect(LiveStatus.reconnecting.title == "Reconnecting")
        #expect(LiveStatus.delayed.title == "Delayed")
        #expect(LiveStatus.paused.title == "Paused")
    }
}
