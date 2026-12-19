//
//  StreamFakes.swift
//  CryptoTrackerTests
//
//  Phase 7B: a stream, a socket, a clock and an alerts server, all driven by hand.
//

import Combine
import Foundation
@testable import CryptoTracker

// MARK: - The ticker's view of the stream

/// What `PriceTicker` sees: a status the test sets, and batches the test sends.
@MainActor
final class FakeLiveStream: LiveQuoteStream {
    let statusSubject = CurrentValueSubject<StreamStatus, Never>(.off)
    var status: AnyPublisher<StreamStatus, Never> { statusSubject.removeDuplicates().eraseToAnyPublisher() }
    var currentStatus: StreamStatus { statusSubject.value }

    private(set) var throttles: [Int?] = []
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private var onBatch: (@MainActor (StreamBatch) -> Void)?

    func setThrottle(_ millis: Int?) { throttles.append(millis) }

    func start(onBatch: @escaping @MainActor (StreamBatch) -> Void) {
        startCount += 1
        self.onBatch = onBatch
        if statusSubject.value == .off { statusSubject.send(.connecting) }
    }

    func stop() {
        stopCount += 1
        statusSubject.send(.off)
    }

    func send(_ batch: StreamBatch) { onBatch?(batch) }
}

// MARK: - The stream's view of the network

/// One socket. The test plays the server: `open()`, `receive(_:)` a frame, `drop()` the connection; and reads
/// what the phone `sent`.
final class FakeSocket: StreamSocket, @unchecked Sendable {
    let events: AsyncStream<StreamEvent>
    private let continuation: AsyncStream<StreamEvent>.Continuation
    private(set) var sent: [String] = []
    private(set) var closedPolitely = false
    private(set) var cancelled = false

    init() {
        (events, continuation) = AsyncStream.makeStream()
    }

    func send(_ text: String) { sent.append(text) }

    func close() {
        closedPolitely = true
        continuation.finish()
    }

    func cancel() {
        cancelled = true
        continuation.yield(.failed)
        continuation.finish()
    }

    // The server's side

    func open() { continuation.yield(.opened) }
    func receive(_ text: String) { continuation.yield(.text(text)) }
    func drop(code: Int = 1006) {
        continuation.yield(.closed(code: code))
        continuation.finish()
    }

    /// The frames sent, decoded, for readable assertions ("subscribe 1000", "auth tok", "auth nil").
    var sentSummary: [String] {
        sent.compactMap { text -> String? in
            guard let data = text.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let type = object["type"] as? String else { return nil }
            switch type {
            case "subscribe": return "subscribe \(object["throttleMs"] ?? "?")"
            case "auth": return "auth \((object["token"] as? String) ?? "nil")"
            default: return type
            }
        }
    }
}

/// Hands out a new `FakeSocket` per connection attempt, and keeps them.
final class FakeConnector: StreamConnector, @unchecked Sendable {
    private(set) var sockets: [FakeSocket] = []
    var last: FakeSocket? { sockets.last }

    func connect() -> StreamSocket {
        let socket = FakeSocket()
        sockets.append(socket)
        return socket
    }
}

/// Counts refreshes; answers with the next token, or nil (the refresh was refused).
@MainActor
final class FakeRefresher: AccessTokenRefreshing {
    private(set) var rejected: [String] = []
    func freshAccessToken(rejected: String) async -> String? {
        self.rejected.append(rejected)
        return nil
    }
}

/// Server frames, as the API writes them (STREAM_PROTOCOL.md).
enum Frames {
    static func hello(heartbeatMs: Int = 15_000) -> String {
        #"{"type":"hello","protocol":1,"heartbeatMs":\#(heartbeatMs),"throttleOptionsMs":[1000,2000,5000],"maxCoins":250}"#
    }
    static func snapshot(seq: Int64, price: String = "100", coin: String = "bitcoin") -> String {
        #"{"type":"snapshot","seq":\#(seq),"quotes":[{"coinId":"\#(coin)","price":"\#(price)","change24hPct":1.5,"updatedAt":"2026-12-19T10:00:00Z","stale":false}]}"#
    }
    static func quotes(seq: Int64, price: String, coin: String = "bitcoin", at: String = "2026-12-19T10:00:05Z") -> String {
        #"{"type":"quotes","seq":\#(seq),"quotes":[{"coinId":"\#(coin)","price":"\#(price)","change24hPct":1.5,"updatedAt":"\#(at)","stale":false}]}"#
    }
    static let heartbeat = #"{"type":"heartbeat","ts":"2026-12-19T10:00:00Z"}"#
    static let authExpired = #"{"type":"auth_expired"}"#
    static func closing(retryMs: Int?) -> String {
        #"{"type":"closing","reason":"restart","retryMs":\#(retryMs.map(String.init) ?? "null")}"#
    }
    static func alert(id: String = "n-1", coin: String = "bitcoin") -> String {
        #"{"type":"alert","notification":{"id":"\#(id)","kind":"PRICE_ALERT","alertId":"a-1","coinId":"\#(coin)","title":"Bitcoin above $65,000","body":"BTC is at $65,120.40.","createdAt":"2026-12-19T10:00:00Z","readAt":null}}"#
    }
}

// MARK: - A clock the test moves

/// `Clock` whose time only moves when the test says. `sleep` parks the caller until `advance(by:)` passes its
/// deadline, so a 30 s backoff or a 30 s heartbeat takes no real time at all.
final class ManualClock: Clock, @unchecked Sendable {
    struct Instant: InstantProtocol {
        var offset: Duration
        func advanced(by duration: Duration) -> Instant { Instant(offset: offset + duration) }
        func duration(to other: Instant) -> Duration { other.offset - offset }
        static func < (lhs: Instant, rhs: Instant) -> Bool { lhs.offset < rhs.offset }
    }

    private struct Sleeper {
        let id: UUID
        let deadline: Instant
        let continuation: CheckedContinuation<Void, Error>
    }

    private let lock = NSLock()
    private var _now = Instant(offset: .zero)
    private var sleepers: [Sleeper] = []

    var now: Instant { lock.withLock { _now } }
    var minimumResolution: Duration { .zero }

    /// How many sleeps are waiting: a test waits for the code to reach its sleep before moving time.
    var sleeperCount: Int { lock.withLock { sleepers.count } }
    /// The longest wait asked for among the sleepers (the reconnect wait, say), from now.
    var pendingDelays: [Duration] {
        lock.withLock { sleepers.map { _now.duration(to: $0.deadline) }.sorted() }
    }

    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                lock.lock()
                if Task.isCancelled {
                    lock.unlock()
                    continuation.resume(throwing: CancellationError())
                } else if deadline <= _now {
                    lock.unlock()
                    continuation.resume()
                } else {
                    sleepers.append(Sleeper(id: id, deadline: deadline, continuation: continuation))
                    lock.unlock()
                }
            }
        } onCancel: {
            lock.lock()
            let index = sleepers.firstIndex { $0.id == id }
            let sleeper = index.map { sleepers.remove(at: $0) }
            lock.unlock()
            sleeper?.continuation.resume(throwing: CancellationError())
        }
    }

    func advance(by duration: Duration) {
        lock.lock()
        _now = _now.advanced(by: duration)
        let due = sleepers.filter { $0.deadline <= _now }
        sleepers.removeAll { $0.deadline <= _now }
        lock.unlock()
        due.forEach { $0.continuation.resume() }
    }
}

// MARK: - The alerts server

/// Plays the alert endpoints. Answers are set per test; every call is recorded.
@MainActor
final class FakeAlertsService: AlertsService {
    var alertsAnswer = AlertsResponseDTO(alerts: [], limit: 50)
    var pages: [String?: NotificationsPageDTO] = [:]
    var unreadCount = 0
    var failure: AppError?

    private(set) var created: [AlertCreateDTO] = []
    private(set) var patched: [(id: String, status: String)] = []
    private(set) var deleted: [String] = []
    private(set) var markedRead: [String] = []
    private(set) var markAllCount = 0
    private(set) var notificationCalls: [(limit: Int?, cursor: String?)] = []
    private(set) var registered: [(id: String, body: DeviceRegisterDTO)] = []

    func alerts() async throws -> AlertsResponseDTO {
        if let failure { throw failure }
        return alertsAnswer
    }

    func createAlert(_ body: AlertCreateDTO) async throws -> AlertDTO {
        if let failure { throw failure }
        created.append(body)
        return AlertDTO(
            id: body.id, coinId: body.coinId, kind: body.kind, price: body.price, currency: body.currency,
            percent: body.percent, repeat: body.repeat, status: "ACTIVE", armed: true, triggerCount: 0
        )
    }

    func updateAlert(id: String, _ body: AlertPatchDTO) async throws -> AlertDTO {
        if let failure { throw failure }
        patched.append((id, body.status))
        let existing = alertsAnswer.alerts.first { $0.id == id }
        return AlertDTO(
            id: id, coinId: existing?.coinId ?? "bitcoin", kind: existing?.kind ?? "PRICE_ABOVE",
            price: existing?.price, currency: existing?.currency, percent: existing?.percent,
            repeat: existing?.repeat, status: body.status, armed: true, triggerCount: existing?.triggerCount
        )
    }

    func deleteAlert(id: String) async throws {
        if let failure { throw failure }
        deleted.append(id)
    }

    func notifications(limit: Int?, cursor: String?) async throws -> NotificationsPageDTO {
        notificationCalls.append((limit, cursor))
        if let failure { throw failure }
        if limit == 1 { return NotificationsPageDTO(notifications: [], unreadCount: unreadCount, nextCursor: nil) }
        return pages[cursor] ?? NotificationsPageDTO(notifications: [], unreadCount: unreadCount, nextCursor: nil)
    }

    func markRead(id: String) async throws {
        if let failure { throw failure }
        markedRead.append(id)
        unreadCount = max(0, unreadCount - 1)
    }

    func markAllRead() async throws -> ReadAllDTO {
        if let failure { throw failure }
        markAllCount += 1
        defer { unreadCount = 0 }
        return ReadAllDTO(marked: unreadCount)
    }

    func registerDevice(installationID: String, _ body: DeviceRegisterDTO) async throws {
        if let failure { throw failure }
        registered.append((installationID, body))
    }
}

extension NotificationDTO {
    static func fixture(id: String, coinID: String = "bitcoin", read: Bool = false) -> NotificationDTO {
        NotificationDTO(
            id: id, kind: "PRICE_ALERT", alertId: "a-1", coinId: coinID,
            title: "Bitcoin above $65,000", body: "BTC is at $65,120.40.", data: nil, quotedAt: nil,
            createdAt: "2026-12-19T10:00:00Z", readAt: read ? "2026-12-19T10:05:00Z" : nil
        )
    }
}

/// A session, signed in or not.
@MainActor
func makeSession(signedIn: Bool, token: String = "tok-1", userID: String = "user-1") -> AuthSession {
    let session = AuthSession(tokenStore: InMemoryTokenStore(), accountStore: InMemoryAccountStore())
    if signedIn {
        session.beginSignIn(AuthTokens(accessToken: token, refreshToken: "r"))
        session.setAccount(Account(id: userID, email: "demo@cryptotracker.app", name: "Demo"))
    }
    return session
}
