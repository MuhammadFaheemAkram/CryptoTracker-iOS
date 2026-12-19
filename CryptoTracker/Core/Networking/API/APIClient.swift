//
//  APIClient.swift
//  CryptoTracker
//
//  Phase 7A: every request to the CryptoTracker API goes through here.
//

import Foundation

/// One request, described as data (so tests can look at what would be sent).
nonisolated struct APIRequest: Sendable {
    var method: String
    /// Relative to the base URL: "market/coins", "me/watchlist/bitcoin".
    var path: String
    var query: [URLQueryItem] = []
    var body: Data?
    var contentType: String?
    /// false for the market and for login / register / refresh: no token, and a 401 there must never
    /// trigger a refresh (on refresh itself it would loop).
    var isAuthenticated = true
    var headers: [String: String] = [:]

    static func get(_ path: String, query: [URLQueryItem] = [], isAuthenticated: Bool = true) -> APIRequest {
        APIRequest(method: "GET", path: path, query: query, isAuthenticated: isAuthenticated)
    }

    static func json(_ method: String, _ path: String, _ body: some Encodable, isAuthenticated: Bool = true) throws -> APIRequest {
        APIRequest(
            method: method,
            path: path,
            body: try JSONEncoder().encode(body),
            contentType: "application/json",
            isAuthenticated: isAuthenticated
        )
    }

    /// A PUT / DELETE / POST without a body.
    static func bodyless(_ method: String, _ path: String) -> APIRequest {
        APIRequest(method: method, path: path)
    }

    /// `application/x-www-form-urlencoded`, for `POST /auth/login` (the OAuth2 password flow: the email goes
    /// in a field called "username").
    static func form(_ path: String, _ fields: [String: String]) -> APIRequest {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let body = fields
            .sorted { $0.key < $1.key }
            .map { key, value in "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)" }
            .joined(separator: "&")
        return APIRequest(
            method: "POST",
            path: path,
            body: Data(body.utf8),
            contentType: "application/x-www-form-urlencoded",
            isAuthenticated: false
        )
    }
}

/// Sends requests, adds the token, and refreshes it when it has expired.
///
/// ### The refresh race
///
/// The sync and a screen can send requests at the same moment and both get a 401. If each refreshed, the
/// second would send a refresh token the first has already rotated away, and the server treats that as a
/// stolen token and ends the whole login. So the first 401 starts ONE refresh task and the others await the
/// same task (Android does the same with a lock in `TokenAuthenticator`). This class runs on the main actor,
/// so checking and setting `refreshTask` can't interleave.
@MainActor
final class APIClient {
    let baseURL: URL
    private let session: URLSession
    private let authSession: AuthSession
    private var refreshTask: Task<AuthTokens, Error>?

    init(baseURL: URL = APIConfiguration.baseURL, session: URLSession = .shared, authSession: AuthSession) {
        self.baseURL = baseURL
        self.session = session
        self.authSession = authSession
    }

    // MARK: - Public

    func send<Response: Decodable>(_ request: APIRequest, as type: Response.Type = Response.self) async throws -> Response {
        let data = try await data(for: request)
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            // The `DecodingError` names the key and the path: the one useful fact when a payload changes shape.
            assertionFailure("Couldn't decode \(Response.self) from \(request.path): \(error)")
            throw AppError.decoding
        }
    }

    /// For answers whose body the app doesn't need (204 No Content, or a 200 nobody reads).
    func sendWithoutResponse(_ request: APIRequest) async throws {
        _ = try await data(for: request)
    }

    /// Phase 7B: a token newer than `rejected`, for the live stream after the server said `auth_expired`.
    ///
    /// The same shared refresh as the REST calls: if a request already refreshed while the stream's message
    /// was on its way, this returns that token without a second refresh (two refreshes would rotate the
    /// refresh token twice, and the server would end the login). nil when there is no session any more.
    func freshAccessToken(rejected: String) async -> String? {
        try? await refreshedTokens(replacing: rejected).accessToken
    }

    // MARK: - Status and refresh

    private func data(for request: APIRequest) async throws -> Data {
        let token = request.isAuthenticated ? authSession.tokens?.accessToken : nil
        if request.isAuthenticated, token == nil { throw AppError.sessionExpired }
        var (data, response) = try await perform(request, accessToken: token)

        if response.statusCode == 401, request.isAuthenticated, let token {
            // An expired access token: refresh (once, shared) and try again, ONCE.
            let fresh = try await refreshedTokens(replacing: token)
            (data, response) = try await perform(request, accessToken: fresh.accessToken)
        }

        guard (200..<300).contains(response.statusCode) else {
            let retryAfter = response.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init)
            throw Self.error(from: data, statusCode: response.statusCode, retryAfterSeconds: retryAfter)
        }
        return data
    }

    /// Tokens newer than `failedAccessToken`, refreshing only if nobody else has.
    private func refreshedTokens(replacing failedAccessToken: String) async throws -> AuthTokens {
        // Another request already refreshed while ours was on its way: use its tokens.
        if let current = authSession.tokens, current.accessToken != failedAccessToken {
            return current
        }
        if let refreshTask {
            do {
                return try await refreshTask.value
            } catch AppError.server(_, _, let status) where status == 401 || status == 403 {
                throw AppError.sessionExpired // the first request already ended the session
            }
        }
        guard let refreshToken = authSession.tokens?.refreshToken else { throw AppError.sessionExpired }

        let task = Task { try await self.callRefresh(refreshToken) }
        refreshTask = task
        defer { refreshTask = nil }
        do {
            let tokens = try await task.value
            authSession.update(tokens)
            return tokens
        } catch AppError.server(_, _, let status) where status == 401 || status == 403 {
            // The refresh token was refused (expired, revoked, or the account was disabled). The session is
            // over, but the app remembers whose data it holds (`SessionState.expired`).
            authSession.expire()
            throw AppError.sessionExpired
        }
        // Offline during the refresh: the error passes through and the person stays signed in (the next
        // request tries again).
    }

    private func callRefresh(_ refreshToken: String) async throws -> AuthTokens {
        let request = try APIRequest.json("POST", "auth/refresh", RefreshRequestDTO(refreshToken: refreshToken), isAuthenticated: false)
        let dto: TokenResponseDTO = try await send(request)
        return AuthTokens(accessToken: dto.accessToken, refreshToken: dto.refreshToken)
    }

    // MARK: - Transport

    private func perform(_ request: APIRequest, accessToken: String?) async throws -> (Data, HTTPURLResponse) {
        var components = URLComponents(url: baseURL.appending(path: request.path), resolvingAgainstBaseURL: false)!
        if !request.query.isEmpty { components.queryItems = request.query }
        var urlRequest = URLRequest(url: components.url!)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body
        urlRequest.timeoutInterval = 15
        // The app keeps its own copy of everything it needs offline (SwiftData). URLSession's cache must never
        // answer for the server: a cached quote would be a price shown as current that isn't.
        urlRequest.cachePolicy = .reloadIgnoringLocalCacheData
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        if let contentType = request.contentType {
            urlRequest.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        if let accessToken {
            urlRequest.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        }
        for (name, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: name)
        }

        do {
            let (data, response) = try await session.data(for: urlRequest)
            guard let http = response as? HTTPURLResponse else { throw AppError.network }
            return (data, http)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError() // the screen went away: nothing to show
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as AppError {
            throw error
        } catch {
            throw AppError.network
        }
    }

    /// The API's error body, as one sentence for people. "Some fields are invalid." alone doesn't help in an
    /// alert, so the first field error is added. A body that isn't ours (a proxy's HTML 502 page) becomes a
    /// generic sentence that still keeps the status.
    nonisolated static func error(from data: Data, statusCode: Int, retryAfterSeconds: Int? = nil) -> AppError {
        guard let dto = try? JSONDecoder().decode(APIErrorDTO.self, from: data) else {
            return .server(message: "The server returned an error (HTTP \(statusCode)).", code: "HTTP_\(statusCode)", statusCode: statusCode)
        }
        var message = dto.detail
        if dto.code == "VALIDATION_ERROR", let first = dto.errors?.first {
            message += " \(first.field ?? "request"): \(first.message)"
        } else if let retryAfterSeconds {
            message += " (Try again in \(waitText(retryAfterSeconds)).)"
        }
        return .server(message: message, code: dto.code, statusCode: statusCode)
    }

    /// A Retry-After wait a person can read: "45 s", "3 min". Minutes round up, so "try again in 3 min" is
    /// never too early.
    nonisolated static func waitText(_ seconds: Int) -> String {
        if seconds < 60 { return "\(max(seconds, 1)) s" }
        let minutes = (seconds + 59) / 60
        if minutes < 60 { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
    }
}
