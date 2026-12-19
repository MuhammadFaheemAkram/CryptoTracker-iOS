//
//  APIClientTests.swift
//  CryptoTrackerTests
//
//  Phase 7A: tokens, refresh and errors, against a stubbed URL loader (no network).
//

import Foundation
import Testing
@testable import CryptoTracker

/// What the stub server answers, and what it saw. Lock-protected: URLSession calls the protocol on its own
/// threads.
nonisolated final class StubServerState: @unchecked Sendable {
    struct Answer {
        var status: Int
        var body: String
        var headers: [String: String] = [:]
    }

    private let lock = NSLock()
    private var _handler: (URLRequest) -> Answer = { _ in Answer(status: 500, body: "") }
    private var _requests: [URLRequest] = []

    var handler: (URLRequest) -> Answer {
        get { lock.withLock { _handler } }
        set { lock.withLock { _handler = newValue } }
    }

    var requests: [URLRequest] { lock.withLock { _requests } }

    func record(_ request: URLRequest) { lock.withLock { _requests.append(request) } }

    func count(path: String) -> Int { requests.filter { $0.url?.path.hasSuffix(path) == true }.count }

    static let shared = StubServerState()
}

/// Answers every request from `StubServerState.shared`, after a short pause, so requests really overlap.
nonisolated final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let state = StubServerState.shared
        state.record(request)
        let answer = state.handler(request)
        Thread.sleep(forTimeInterval: 0.05)
        let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: "HTTP/1.1", headerFields: answer.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// A server whose access token "old" has expired and whose refresh hands out "new".
@Suite("API client", .serialized)
@MainActor
struct APIClientTests {

    private struct Ping: Decodable, Equatable { let ok: Bool }

    private func makeClient(tokens: AuthTokens? = AuthTokens(accessToken: "old", refreshToken: "refresh-1")) -> (APIClient, AuthSession) {
        let session = AuthSession(tokenStore: InMemoryTokenStore(), accountStore: InMemoryAccountStore())
        if let tokens {
            session.beginSignIn(tokens)
            session.setAccount(Account(id: "user-1", email: "demo@cryptotracker.app", name: "Demo"))
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let client = APIClient(baseURL: URL(string: "http://stub.test/v1/")!, session: URLSession(configuration: configuration), authSession: session)
        return (client, session)
    }

    /// Market data is public; on account paths Bearer "new" works and anything else is 401. The refresh answers with the result of `refresh`.
    private func installServer(refresh: StubServerState.Answer = .init(status: 200, body: #"{"access_token":"new","refresh_token":"refresh-2","token_type":"bearer"}"#)) {
        let state = StubServerState.shared
        state.handler = { request in
            if request.url?.path.hasSuffix("auth/refresh") == true { return refresh }
            if request.url?.path.contains("/market/") == true { return .init(status: 200, body: #"{"ok":true}"#) } // public
            if request.value(forHTTPHeaderField: "Authorization") == "Bearer new" {
                return .init(status: 200, body: #"{"ok":true}"#)
            }
            return .init(status: 401, body: #"{"detail":"Not signed in.","code":"UNAUTHORIZED"}"#)
        }
    }

    private func requestsSince(_ start: Int) -> [URLRequest] { Array(StubServerState.shared.requests.dropFirst(start)) }

    @Test("An expired access token is refreshed and the request retried, with the new tokens kept")
    func refreshAndRetry() async throws {
        installServer()
        let (client, session) = makeClient()
        let start = StubServerState.shared.requests.count

        let answer: Ping = try await client.send(.get("me"))

        #expect(answer == Ping(ok: true))
        #expect(session.tokens == AuthTokens(accessToken: "new", refreshToken: "refresh-2"))
        let paths = requestsSince(start).compactMap { $0.url?.path }
        #expect(paths == ["/v1/me", "/v1/auth/refresh", "/v1/me"])
    }

    @Test("Three requests failing at once share ONE refresh (a refresh token works only once)")
    func singleFlightRefresh() async throws {
        installServer()
        let (client, _) = makeClient()
        let start = StubServerState.shared.requests.count

        async let a: Ping = client.send(.get("me"))
        async let b: Ping = client.send(.get("me/watchlist"))
        async let c: Ping = client.send(.get("me/settings"))
        let answers = try await [a, b, c]

        #expect(answers.allSatisfy { $0.ok })
        #expect(requestsSince(start).filter { $0.url?.path.hasSuffix("auth/refresh") == true }.count == 1)
    }

    @Test("A refused refresh ends the session (expired, not guest) and says so")
    func refusedRefreshExpires() async throws {
        installServer(refresh: .init(status: 401, body: #"{"detail":"Refresh token revoked.","code":"UNAUTHORIZED"}"#))
        let (client, session) = makeClient()

        await #expect(throws: AppError.sessionExpired) {
            let _: Ping = try await client.send(.get("me"))
        }
        #expect(session.current == .expired(Account(id: "user-1", email: "demo@cryptotracker.app", name: "Demo")))
        #expect(session.tokens == nil)
    }

    @Test("A refresh that fails for a temporary reason keeps the person signed in")
    func temporaryRefreshFailure() async throws {
        installServer(refresh: .init(status: 503, body: #"{"detail":"Down for a moment.","code":"UNAVAILABLE"}"#))
        let (client, session) = makeClient()

        await #expect(throws: AppError.self) {
            let _: Ping = try await client.send(.get("me"))
        }
        #expect(session.current.isSignedIn)
    }

    @Test("A request still refused after a refresh fails, rather than refreshing forever")
    func noRefreshLoop() async throws {
        StubServerState.shared.handler = { request in
            if request.url?.path.hasSuffix("auth/refresh") == true {
                return .init(status: 200, body: #"{"access_token":"also-bad","refresh_token":"r","token_type":"bearer"}"#)
            }
            return .init(status: 401, body: #"{"detail":"Not signed in.","code":"UNAUTHORIZED"}"#)
        }
        let (client, _) = makeClient()
        let start = StubServerState.shared.requests.count

        await #expect(throws: AppError.self) {
            let _: Ping = try await client.send(.get("me"))
        }
        #expect(requestsSince(start).count == 3)
    }

    @Test("An account request with nobody signed in fails without touching the network")
    func noTokenNoRequest() async throws {
        installServer()
        let (client, _) = makeClient(tokens: nil)
        let start = StubServerState.shared.requests.count

        await #expect(throws: AppError.sessionExpired) {
            let _: Ping = try await client.send(.get("me"))
        }
        #expect(requestsSince(start).isEmpty)
    }

    @Test("Requests carry the token, ask for JSON and never use the URL cache")
    func headers() async throws {
        installServer()
        let (client, _) = makeClient(tokens: AuthTokens(accessToken: "new", refreshToken: "r"))
        let start = StubServerState.shared.requests.count

        let _: Ping = try await client.send(.get("market/quotes", query: [URLQueryItem(name: "ids", value: "bitcoin")], isAuthenticated: false))
        let _: Ping = try await client.send(.get("me"))

        let sent = requestsSince(start)
        #expect(sent[0].value(forHTTPHeaderField: "Authorization") == nil) // public market data: no token
        #expect(sent[0].url?.query == "ids=bitcoin")
        #expect(sent[1].value(forHTTPHeaderField: "Authorization") == "Bearer new")
        #expect(sent[1].value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(sent[1].cachePolicy == .reloadIgnoringLocalCacheData)
    }

    @Test("A server error becomes its own sentence, with the wait from Retry-After")
    func serverErrors() async throws {
        StubServerState.shared.handler = { _ in
            .init(status: 429, body: #"{"detail":"Too many requests.","code":"RATE_LIMITED"}"#, headers: ["Retry-After": "40"])
        }
        let (client, _) = makeClient(tokens: AuthTokens(accessToken: "new", refreshToken: "r"))

        await #expect(throws: AppError.server(message: "Too many requests. (Try again in 40 s.)", code: "RATE_LIMITED", statusCode: 429)) {
            let _: Ping = try await client.send(.get("market/coins", isAuthenticated: false))
        }
    }

    @Test("A body that isn't the API's (a proxy's HTML page) still keeps the status")
    func foreignErrorBody() {
        let error = APIClient.error(from: Data("<html>Bad gateway</html>".utf8), statusCode: 502)
        #expect(error == .server(message: "The server returned an error (HTTP 502).", code: "HTTP_502", statusCode: 502))
        #expect(error.isTemporary)
    }

    @Test("The login form is URL-encoded, so a password with & or + arrives intact")
    func formEncoding() throws {
        let request = APIRequest.form("auth/login", ["username": "demo@cryptotracker.app", "password": "a&b+c d"])
        let body = String(decoding: try #require(request.body), as: UTF8.self)
        #expect(body == "password=a%26b%2Bc%20d&username=demo%40cryptotracker.app")
        #expect(request.contentType == "application/x-www-form-urlencoded")
        #expect(!request.isAuthenticated)
    }
}
