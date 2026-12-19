//
//  MarketStream.swift
//  CryptoTracker
//
//  Phase 7B: the live market over a WebSocket (the API's GET /v1/ws, protocol v1).
//

import Combine
import Foundation

/// Where the live connection is, for the Market's "Live / Reconnecting / Delayed" chip.
nonisolated enum StreamStatus: Equatable, Sendable {
    /// Not connected on purpose: the app is in the background.
    case off
    /// Opening the first connection after the app came to the foreground.
    case connecting
    /// Subscribed: prices arrive as they move.
    case live
    /// Connected but not subscribed: the Paused setting. Alerts still arrive.
    case paused
    /// The connection dropped; waiting to try again (the ticker polls REST meanwhile).
    case reconnecting
    /// The server asked us NOT to reconnect by ourselves (too many connections from this network). Prices come
    /// from REST polling until the app next comes to the foreground.
    case gaveUp

    /// The stream can't deliver right now: the ticker's REST poll stands in.
    var needsFallback: Bool { self == .reconnecting || self == .gaveUp }
}

/// One batch of prices from the stream, numbered by the market's `seq` (which never goes back).
nonisolated struct StreamBatch: Equatable, Sendable {
    let seq: Int64
    let quotes: [QuoteDTO]
    /// A snapshot (after every subscribe) holds every subscribed coin; `quotes` only what moved.
    let isSnapshot: Bool
}

/// What `PriceTicker` needs from a live source. A protocol so the ticker's tests drive a fake stream by hand.
@MainActor
protocol LiveQuoteStream: AnyObject {
    var status: AnyPublisher<StreamStatus, Never> { get }
    var currentStatus: StreamStatus { get }
    /// At most one batch per `millis`, or nil for none (Paused). Any time, connected or not.
    func setThrottle(_ millis: Int?)
    /// Connects and stays connected until `stop()`. Calling it while running does nothing.
    func start(onBatch: @escaping @MainActor (StreamBatch) -> Void)
    func stop()
}

/// Refreshes the token the stream signed in with after `auth_expired`. In the app: `APIClient`, so the stream
/// shares the REST calls' single refresh.
@MainActor
protocol AccessTokenRefreshing: AnyObject {
    func freshAccessToken(rejected: String) async -> String?
}

extension APIClient: AccessTokenRefreshing {}

/// The live market over a WebSocket.
///
/// `PriceTicker` owns one and turns its batches into the same `CurrentValueSubject<[String: Quote]>` the app
/// has published since Phase 3, so no screen knows the stream exists. This class is only the connection:
///
/// ```text
///   start() ──▶ connect ──▶ hello ──▶ subscribe {all, throttleMs} ──▶ snapshot ──▶ quotes, quotes, heartbeat…
///                  ▲                  auth {token} (if signed in) ──▶ authed       alert (one of mine fired)
///                  │
///                  └── the socket ended:  `closing` said retryMs  → wait that long (the server spreads us out)
///                                         `closing` said null     → don't loop (gave up until the next start)
///                                         no `closing` (1006)     → backoff 1 s, 2 s, 4 s… 30 s, with jitter
/// ```
///
/// **One actor, no locks.** Every socket event arrives through an ordered `AsyncStream` and is handled on the
/// main actor, one at a time, together with "the interval changed" and "the token changed". So what this
/// connection was told, and whether the hello came, is never touched by two threads at once. (Android gets the
/// same guarantee from one coroutine reading a `Channel`.)
///
/// **Dead connections are noticed.** The server sends *something* at least every `heartbeatMs` (15 s).
/// Silence for twice that means the connection is dead even if TCP hasn't noticed (a train tunnel, a NAT that
/// forgot us): the socket is dropped and a new one opened.
///
/// **The server remembers nothing.** After every (re)connect the phone sends its subscription and its token
/// again; the snapshot that answers the subscribe makes the prices right again, so a reconnect never leaves a
/// coin stuck at an old price.
@MainActor
final class MarketStream: LiveQuoteStream {

    private let connector: StreamConnector
    private let session: AuthSession
    private let refresher: AccessTokenRefreshing
    /// Injected so tests run the reconnect and heartbeat rules on a clock they move by hand.
    private let clock: any Clock<Duration>
    /// 0...n inclusive: the jitter. Injected so tests know the wait.
    private let random: (Int) -> Int

    private let statusSubject = CurrentValueSubject<StreamStatus, Never>(.off)
    private let alertsSubject = PassthroughSubject<NotificationDTO, Never>()

    var status: AnyPublisher<StreamStatus, Never> { statusSubject.removeDuplicates().eraseToAnyPublisher() }
    var currentStatus: StreamStatus { statusSubject.value }

    /// Price alerts that fired for the signed-in person, as they happen. Every one arrives (never conflated).
    var alerts: AnyPublisher<NotificationDTO, Never> { alertsSubject.eraseToAnyPublisher() }

    /// How often prices should come, or nil = unsubscribed (Paused). Sent on every connect and change.
    private(set) var throttleMs: Int?
    private var onBatch: (@MainActor (StreamBatch) -> Void)?
    private var loop: Task<Void, Never>?
    /// The connection that is up right now, if any: setting changes are sent to it.
    private var connection: Connection?
    private var cancellables = Set<AnyCancellable>()

    init(
        connector: StreamConnector,
        session: AuthSession,
        refresher: AccessTokenRefreshing,
        clock: any Clock<Duration> = ContinuousClock(),
        random: @escaping (Int) -> Int = { Int.random(in: 0...$0) }
    ) {
        self.connector = connector
        self.session = session
        self.refresher = refresher
        self.clock = clock
        self.random = random

        // Sign-in, every refresh, expiry, sign-out: the open connection hears about it at once. dropFirst: the
        // current token is sent when the hello arrives, not before.
        session.streamTokenChanges
            .dropFirst()
            .sink { [weak self] _ in self?.connection?.sendState() }
            .store(in: &cancellables)
    }

    // MARK: - Control

    func setThrottle(_ millis: Int?) {
        throttleMs = millis
        connection?.sendState()
    }

    func start(onBatch: @escaping @MainActor (StreamBatch) -> Void) {
        self.onBatch = onBatch
        guard loop == nil else { return }
        loop = Task { [weak self] in await self?.connectLoop() }
    }

    /// The app went to the background: close the socket and stop retrying.
    func stop() {
        loop?.cancel()
        loop = nil
        statusSubject.send(.off)
    }

    // MARK: - The loop: one connection at a time, and how long to wait between them

    private func connectLoop() async {
        var failures = 0
        while !Task.isCancelled {
            statusSubject.send(failures == 0 ? .connecting : .reconnecting)
            let ending = await connectOnce()
            guard !Task.isCancelled else { return } // stop(): it already said .off
            // A connection the server said hello on was a success: the next drop backs off from 1 s again.
            if ending.wasUp { failures = 0 }

            let wait: Duration?
            if let closing = ending.closing {
                wait = closing.retryMs.map { .milliseconds($0) } // the server's own wait, or nil = don't retry
            } else {
                wait = backoff(failures: failures)
            }
            failures += 1
            guard let wait else {
                // Until stop(): the next start (the app back in the foreground, a person's action) tries again.
                statusSubject.send(.gaveUp)
                return
            }
            statusSubject.send(.reconnecting)
            do {
                try await clock.sleep(for: wait)
            } catch {
                return // cancelled while waiting
            }
        }
    }

    /// "Equal jitter": half the step fixed, half random. 1 s, 2 s, 4 s … up to 30 s, never zero: a server that
    /// just crashed shouldn't get every phone back in the same millisecond, nor one phone hammering it at 0 s.
    func backoff(failures: Int) -> Duration {
        let step = min(30_000, 1_000 << min(failures, 5))
        return .milliseconds(step / 2 + random(step / 2))
    }

    /// Opens one socket and runs it until it ends: closed, broken, silent, or `stop()`.
    private func connectOnce() async -> Ending {
        let socket = connector.connect()
        let connection = Connection(socket: socket, stream: self)
        self.connection = connection
        connection.armWatchdog()

        events: for await event in socket.events {
            switch event {
            case .opened:
                continue // wait for the hello: it says how often the server will speak
            case .text(let text):
                connection.handle(text)
            case .closed, .failed:
                break events
            }
        }

        connection.finish()
        if self.connection === connection { self.connection = nil }
        // stop() cancelled us: close politely, so the server frees the slot. Otherwise the socket ended (closed,
        // broken, or silent): drop what's left; a silent socket would never finish a close handshake.
        if Task.isCancelled { socket.close() } else { socket.cancel() }
        return connection.ending
    }

    // MARK: - For Connection

    fileprivate func setStatus(_ status: StreamStatus) {
        statusSubject.send(status)
    }

    fileprivate func deliver(_ batch: StreamBatch) {
        onBatch?(batch)
    }

    fileprivate func publish(alert: NotificationDTO) {
        alertsSubject.send(alert)
    }

    /// `auth_expired`: refresh (sharing the REST calls' refresh). The new token reaches `AuthSession`, whose
    /// change sends `auth` again; a refused refresh ends the session, and that change sends `auth: null`.
    fileprivate func refreshToken(rejected: String) {
        Task { [refresher] in _ = await refresher.freshAccessToken(rejected: rejected) }
    }

    fileprivate var currentToken: String? { session.streamToken }

    fileprivate func sleep(for duration: Duration) async throws {
        try await clock.sleep(for: duration)
    }
}

// MARK: - One connection

/// The state of ONE connection. Only ever touched on the main actor, from `connectOnce` and the setting changes.
@MainActor
private final class Connection {
    private let socket: StreamSocket
    private unowned let stream: MarketStream

    private(set) var helloSeen = false
    /// Silence for this long = dead. Until the hello says otherwise: 2 × the protocol's 15 s.
    private var deadAfter: Duration = .seconds(30)
    private var throttleOptions = [1_000, 2_000, 5_000]
    private var closing: (reason: String?, retryMs: Int?)?
    private var watchdog: Task<Void, Never>?

    /// What THIS connection was told, so only a change is sent.
    private var subscribed = false
    private var sentThrottle: Int?
    /// The token this connection is signed in with. nil = signed out, which is how every connection starts.
    private var sentToken: String?

    init(socket: StreamSocket, stream: MarketStream) {
        self.socket = socket
        self.stream = stream
    }

    var ending: MarketStream.Ending {
        MarketStream.Ending(wasUp: helloSeen, closing: closing)
    }

    /// (Re)starts the silence timer. Counted from the last thing the SERVER sent (or from the connect): the
    /// phone's own setting changes must not keep a dead socket alive.
    func armWatchdog() {
        watchdog?.cancel()
        let deadAfter = deadAfter
        watchdog = Task { [weak self, stream, socket] in
            do {
                try await stream.sleep(for: deadAfter)
            } catch {
                return // re-armed or finished
            }
            guard self != nil else { return }
            socket.cancel() // ends the socket's events: connectOnce returns and the loop reconnects
        }
    }

    func finish() {
        watchdog?.cancel()
        watchdog = nil
    }

    func handle(_ text: String) {
        let message = ServerMessage.decode(text)
        if case .hello(let heartbeatMs, let options) = message {
            helloSeen = true
            deadAfter = .milliseconds(2 * heartbeatMs)
            if !options.isEmpty { throttleOptions = options }
        }
        armWatchdog() // any frame, even one this app can't read, proves the connection is alive

        switch message {
        case .hello:
            sendState()
        case .snapshot(let seq, let quotes):
            stream.setStatus(subscribed ? .live : .paused)
            stream.deliver(StreamBatch(seq: seq, quotes: quotes, isSnapshot: true))
        case .quotes(let seq, let quotes):
            stream.deliver(StreamBatch(seq: seq, quotes: quotes, isSnapshot: false))
        case .closing(let reason, let retryMs):
            closing = (reason, retryMs) // the close frame follows; this wait decides the reconnect
        case .alert(let notification):
            stream.publish(alert: notification)
        case .authExpired:
            if let sentToken { stream.refreshToken(rejected: sentToken) }
        case .heartbeat, .authed, .error, .pong, .unknown, .none:
            break // liveness only (the watchdog above), or nothing to do
        }
    }

    /// Sends the subscription and the token, but only what differs from what this connection was told.
    func sendState() {
        guard helloSeen else { return } // before the hello the server isn't listening yet

        let wanted = stream.throttleMs.map(nearestOption)
        if !subscribed && wanted != nil || subscribed && wanted != sentThrottle {
            if let wanted {
                socket.send(ClientMessage.subscribeAll(throttleMs: wanted))
                subscribed = true
                // Live once the snapshot answers; until then the previous status stands.
            } else {
                socket.send(ClientMessage.unsubscribe())
                subscribed = false
                stream.setStatus(.paused)
            }
            sentThrottle = wanted
        } else if !subscribed && wanted == nil {
            stream.setStatus(.paused) // Paused from the start: connected, quiet
        }

        // Only a change is sent. A fresh connection is already signed out (sentToken starts nil), so a guest
        // never sends `auth: null`; it's sent only to sign OUT a connection this phone signed in.
        let token = stream.currentToken
        if token != sentToken {
            socket.send(ClientMessage.auth(token: token))
            sentToken = token
        }
    }

    /// The server only takes its own throttles (1 s / 2 s / 5 s): the closest one.
    private func nearestOption(_ millis: Int) -> Int {
        throttleOptions.min { abs($0 - millis) < abs($1 - millis) } ?? millis
    }
}

extension MarketStream {
    /// How one connection ended: whether the server said hello (it was up), and its `closing`, if it sent one.
    fileprivate struct Ending {
        let wasUp: Bool
        let closing: (reason: String?, retryMs: Int?)?
    }
}
