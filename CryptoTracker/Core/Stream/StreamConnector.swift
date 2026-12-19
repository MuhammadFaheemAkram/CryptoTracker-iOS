//
//  StreamConnector.swift
//  CryptoTracker
//
//  Phase 7B: the WebSocket behind an interface, so tests can play the server.
//

import Foundation

/// What one socket reports, in order.
nonisolated enum StreamEvent: Equatable, Sendable {
    /// The handshake succeeded. (The server's `hello` follows; that's what counts as "up".)
    case opened
    case text(String)
    /// The server closed with this code (1012 a deploy, 4000 the connection's hour, …).
    case closed(code: Int)
    /// The connection broke: no network, refused, reset, or cancelled by the app.
    case failed
}

/// One connection. `events` ends (finishes) when the connection does, whichever side ended it.
nonisolated protocol StreamSocket: AnyObject, Sendable {
    var events: AsyncStream<StreamEvent> { get }
    func send(_ text: String)
    /// A polite close (1000): the app went to the background. The server frees the slot at once.
    func close()
    /// Drop it now, no handshake: a silent socket would never answer a close. Ends `events`.
    func cancel()
}

/// Opens sockets. One per connection attempt.
nonisolated protocol StreamConnector: Sendable {
    func connect() -> StreamSocket
}

// MARK: - URLSession

/// The real connector: `URLSessionWebSocketTask` on `GET /v1/ws`.
///
/// The ws URL comes from the REST base URL, so one setting (`CRYPTOTRACKER_API_BASE_URL` in the xcconfig)
/// points both at the same server: `http://127.0.0.1:8096/v1/` → `ws://127.0.0.1:8096/v1/ws`.
nonisolated struct URLSessionStreamConnector: StreamConnector {
    let url: URL

    init(baseURL: URL) {
        self.url = Self.streamURL(from: baseURL)
    }

    static func streamURL(from baseURL: URL) -> URL {
        var components = URLComponents(url: baseURL.appending(path: "ws"), resolvingAgainstBaseURL: false)!
        components.scheme = components.scheme == "https" ? "wss" : "ws"
        return components.url!
    }

    func connect() -> StreamSocket {
        URLSessionStreamSocket(url: url)
    }
}

/// One `URLSessionWebSocketTask`, turned into an ordered stream of events.
///
/// URLSession calls back on its own queue; everything here only feeds the `AsyncStream`'s continuation, which
/// is safe to call from any thread and keeps the order. `MarketStream` reads the events one by one on the
/// main actor, so the connection's state needs no lock (Android does the same with a `Channel`).
///
/// Each socket gets its own `URLSession`: a session holds its delegate strongly, so the session is invalidated
/// when the socket ends, and nothing outlives the connection.
nonisolated final class URLSessionStreamSocket: NSObject, StreamSocket, URLSessionWebSocketDelegate, @unchecked Sendable {
    let events: AsyncStream<StreamEvent>
    private let continuation: AsyncStream<StreamEvent>.Continuation
    private var session: URLSession!
    private var task: URLSessionWebSocketTask!

    init(url: URL) {
        (events, continuation) = AsyncStream.makeStream(of: StreamEvent.self)
        super.init()
        let configuration = URLSessionConfiguration.default
        // The handshake on a dead network should fail in seconds, so the reconnect (and the REST fallback)
        // starts; a socket that's up is kept alive by the protocol's own heartbeat, not by this timeout.
        configuration.timeoutIntervalForRequest = 10
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        task = session.webSocketTask(with: url)
        task.resume()
    }

    func send(_ text: String) {
        // Fire and forget: a send that fails means the socket is breaking, and the receive side reports that.
        task.send(.string(text)) { _ in }
    }

    func close() {
        task.cancel(with: .normalClosure, reason: nil)
        continuation.finish()
        session.finishTasksAndInvalidate()
    }

    func cancel() {
        task.cancel()
        continuation.yield(.failed)
        continuation.finish()
        session.invalidateAndCancel()
    }

    // MARK: - Receiving

    /// One frame at a time, for as long as the socket lives. A text frame is a message; binary frames aren't
    /// part of protocol v1 and are skipped.
    private func receiveNext() {
        task.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(.string(let text)):
                continuation.yield(.text(text))
                receiveNext()
            case .success:
                receiveNext()
            case .failure:
                // The socket ended. If it was a close frame, `didCloseWith` reports the code; either way the
                // events end here, and `closing` (already received) says how long to wait.
                continuation.yield(.failed)
                continuation.finish()
            }
        }
    }

    // MARK: - URLSessionWebSocketDelegate

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        continuation.yield(.opened)
        receiveNext()
    }

    func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didCloseWith closeCode: URLSessionWebSocketTask.CloseCode,
        reason: Data?
    ) {
        continuation.yield(.closed(code: closeCode.rawValue))
        continuation.finish()
        session.finishTasksAndInvalidate()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        // The handshake failed (server down, no network) or the connection broke.
        continuation.yield(.failed)
        continuation.finish()
        session.finishTasksAndInvalidate()
    }
}

// MARK: - Silent

/// A connector whose sockets never open and never end: the safe default for previews and tests that build an
/// `AppEnvironment` (the bundled fake market has no stream behind it). The stream stays "connecting", so the
/// ticker neither polls nor touches the network.
nonisolated struct SilentStreamConnector: StreamConnector {
    func connect() -> StreamSocket { SilentStreamSocket() }
}

nonisolated final class SilentStreamSocket: StreamSocket, @unchecked Sendable {
    let events: AsyncStream<StreamEvent>
    private let continuation: AsyncStream<StreamEvent>.Continuation

    init() {
        (events, continuation) = AsyncStream.makeStream(of: StreamEvent.self)
    }

    func send(_ text: String) {}
    func close() { continuation.finish() }
    func cancel() { continuation.finish() }
}
