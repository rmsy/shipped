// TokenManager.swift
import Foundation

/// SharedKit is Firebase-free so extensions can link it without blowing their
/// ~6 MB memory cap. The main app injects Firebase-backed logic (App Check
/// token attachment) via this closure instead of importing Firebase here.
public typealias RequestAuthorizer = @Sendable (inout URLRequest) async -> Void

/// Public, `Sendable` token record that `TokenManager` hands back to callers
/// and persists to `TokenStorage`.
public struct Tokens: Sendable, Equatable, Codable {
    public let accessToken: String
    public let refreshToken: String
    public let accessExpiresAt: Date
    public let refreshExpiresAt: Date?

    public init(accessToken: String,
                refreshToken: String,
                accessExpiresAt: Date,
                refreshExpiresAt: Date?) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.accessExpiresAt = accessExpiresAt
        self.refreshExpiresAt = refreshExpiresAt
    }
}

public enum TokenManagerError: Error, Equatable, CustomStringConvertible {
    case notSignedIn
    case tokenRequestFailed(status: Int, body: String?)
    case oauthError(code: String, description: String?)
    case invalidResponse(body: String?)

    public var description: String {
        switch self {
        case .notSignedIn:
            return "not signed in"
        case .tokenRequestFailed(let status, let body):
            return "token request HTTP \(status): \(body ?? "<no body>")"
        case .oauthError(let code, let description):
            return "GitHub OAuth error: \(code)\(description.map { " — \($0)" } ?? "")"
        case .invalidResponse(let body):
            return "invalid response from GitHub: \(body ?? "<no body>")"
        }
    }
}

/// Actor that owns GitHub OAuth tokens. Handles the initial PKCE code
/// exchange, proactive refresh near expiry, and forced refresh after a 401
/// from the REST client. Never exposes mutating state outside its isolation.
public actor TokenManager {
    // MARK: - Keychain account names
    public static let accessAccount = "github.oauth.access"
    public static let refreshAccount = "github.oauth.refresh"
    public static let expiryAccount = "github.oauth.expiry"
    public static let refreshExpiryAccount = "github.oauth.refresh-expiry"

    // MARK: - Config
    public static let defaultAccessLifetime: TimeInterval = 8 * 60 * 60  // 8h

    private let storage: TokenStorage
    private let workerBaseURL: URL
    private let session: URLSession
    private let now: @Sendable () -> Date
    private let proactiveRefreshWindow: TimeInterval
    private let authorizer: RequestAuthorizer?

    public init(storage: TokenStorage,
                workerBaseURL: URL,
                session: URLSession = .shared,
                now: @escaping @Sendable () -> Date = { Date() },
                proactiveRefreshWindow: TimeInterval = 300,
                authorizer: RequestAuthorizer? = nil) {
        self.storage = storage
        self.workerBaseURL = workerBaseURL
        self.session = session
        self.now = now
        self.proactiveRefreshWindow = proactiveRefreshWindow
        self.authorizer = authorizer
    }

    // MARK: - Public API

    /// Exchanges a freshly received OAuth authorization `code` (plus the
    /// original PKCE verifier) for an access + refresh token pair via the
    /// Worker's `/oauth/exchange` endpoint. The Worker adds `client_id` +
    /// `client_secret` server-side before forwarding to GitHub; this device
    /// never sees those values. Persists the result before returning.
    public func exchangeCode(code: String,
                             codeVerifier: String,
                             redirectURI: String) async throws -> Tokens {
        let payload: [String: String] = [
            "code": code,
            "code_verifier": codeVerifier,
            "redirect_uri": redirectURI,
        ]
        let tokens = try await post(path: "oauth/exchange", json: payload)
        try persist(tokens)
        return tokens
    }

    /// Returns a valid access token. Refreshes proactively if the current
    /// token expires within `proactiveRefreshWindow` seconds.
    public func currentAccessToken() async throws -> String {
        guard let existing = try load() else {
            throw TokenManagerError.notSignedIn
        }
        if existing.accessExpiresAt.timeIntervalSince(now()) < proactiveRefreshWindow {
            let refreshed = try await refresh(using: existing)
            try persist(refreshed)
            return refreshed.accessToken
        }
        return existing.accessToken
    }

    /// Unconditional refresh — called after a 401 from `GitHubClient`.
    @discardableResult
    public func forceRefresh() async throws -> String {
        guard let existing = try load() else {
            throw TokenManagerError.notSignedIn
        }
        let refreshed = try await refresh(using: existing)
        try persist(refreshed)
        return refreshed.accessToken
    }

    /// Returns the currently-persisted tokens, if any.
    public func loadTokens() throws -> Tokens? {
        try load()
    }

    /// Overwrites the persisted tokens.
    public func store(_ tokens: Tokens) throws {
        try persist(tokens)
    }

    /// Deletes all token state from storage.
    public func clear() throws {
        try storage.delete(account: Self.accessAccount)
        try storage.delete(account: Self.refreshAccount)
        try storage.delete(account: Self.expiryAccount)
        try storage.delete(account: Self.refreshExpiryAccount)
    }

    // MARK: - Internals

    private func refresh(using existing: Tokens) async throws -> Tokens {
        let payload: [String: String] = [
            "refresh_token": existing.refreshToken,
        ]
        let response = try await postDecoded(path: "oauth/refresh", json: payload)
        let accessExpiresAt = now().addingTimeInterval(
            TimeInterval(response.expires_in ?? Int(Self.defaultAccessLifetime))
        )
        let refreshExpiresAt: Date? = response.refresh_token_expires_in.map {
            now().addingTimeInterval(TimeInterval($0))
        } ?? existing.refreshExpiresAt
        // GitHub rotates refresh tokens, but if the response omits one we
        // must keep the old one.
        let refreshToken = response.refresh_token ?? existing.refreshToken
        return Tokens(accessToken: response.access_token,
                      refreshToken: refreshToken,
                      accessExpiresAt: accessExpiresAt,
                      refreshExpiresAt: refreshExpiresAt)
    }

    private func post(path: String, json: [String: String]) async throws -> Tokens {
        let response = try await postDecoded(path: path, json: json)
        let accessExpiresAt = now().addingTimeInterval(
            TimeInterval(response.expires_in ?? Int(Self.defaultAccessLifetime))
        )
        let refreshExpiresAt: Date? = response.refresh_token_expires_in.map {
            now().addingTimeInterval(TimeInterval($0))
        }
        guard let refreshToken = response.refresh_token else {
            // GitHub's PKCE exchange always returns a refresh token when
            // "Expire user authorization tokens" is enabled for the App.
            throw TokenManagerError.invalidResponse(body: nil)
        }
        return Tokens(accessToken: response.access_token,
                      refreshToken: refreshToken,
                      accessExpiresAt: accessExpiresAt,
                      refreshExpiresAt: refreshExpiresAt)
    }

    /// POSTs a JSON body to the Worker's OAuth proxy and returns the decoded
    /// success response. The Worker forwards to GitHub with `client_id` +
    /// `client_secret` added server-side. GitHub reports most OAuth-layer
    /// failures (bad code, expired code, verifier mismatch) as HTTP 200 with
    /// a JSON body like `{"error": "...", "error_description": "..."}`, and
    /// the Worker proxies that verbatim — so we inspect the body before
    /// attempting success decode.
    private func postDecoded(path: String, json: [String: String]) async throws -> TokenResponse {
        let url = workerBaseURL.appendingPathComponent(path)
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Shipped/0.1 (iOS)", forHTTPHeaderField: "User-Agent")
        req.httpBody = try JSONEncoder().encode(json)
        await authorizer?(&req)
        #if DEBUG
        let redacted = json.keys.sorted().map { k -> String in
            let v = json[k] ?? ""
            let hidden: Set<String> = ["code", "code_verifier", "refresh_token"]
            return hidden.contains(k) ? "\(k)=<\(v.count)ch>" : "\(k)=\(v)"
        }.joined(separator: ",")
        print("[TokenManager] POST \(url.absoluteString) body={\(redacted)}")
        #endif
        let (data, response) = try await session.data(for: req)
        #if DEBUG
        print("[TokenManager] response body: \(String(data: data, encoding: .utf8) ?? "<binary>")")
        #endif
        guard let http = response as? HTTPURLResponse else {
            throw TokenManagerError.invalidResponse(body: String(data: data, encoding: .utf8))
        }
        guard (200..<300).contains(http.statusCode) else {
            throw TokenManagerError.tokenRequestFailed(
                status: http.statusCode,
                body: String(data: data, encoding: .utf8)
            )
        }
        // GitHub returns OAuth errors as 200 + JSON {error, error_description}.
        // The Worker proxies those through, so we handle the same shape here.
        if let err = try? JSONDecoder().decode(OAuthErrorResponse.self, from: data),
           let code = err.error {
            throw TokenManagerError.oauthError(code: code, description: err.error_description)
        }
        do {
            return try JSONDecoder().decode(TokenResponse.self, from: data)
        } catch {
            throw TokenManagerError.invalidResponse(body: String(data: data, encoding: .utf8))
        }
    }

    private func load() throws -> Tokens? {
        guard
            let access = try storage.getString(account: Self.accessAccount),
            let refresh = try storage.getString(account: Self.refreshAccount),
            let expiryString = try storage.getString(account: Self.expiryAccount),
            let expiryEpoch = TimeInterval(expiryString)
        else {
            return nil
        }
        let accessExpiresAt = Date(timeIntervalSince1970: expiryEpoch)
        let refreshExpiresAt: Date?
        if let s = try storage.getString(account: Self.refreshExpiryAccount),
           let epoch = TimeInterval(s) {
            refreshExpiresAt = Date(timeIntervalSince1970: epoch)
        } else {
            refreshExpiresAt = nil
        }
        return Tokens(accessToken: access,
                      refreshToken: refresh,
                      accessExpiresAt: accessExpiresAt,
                      refreshExpiresAt: refreshExpiresAt)
    }

    private func persist(_ tokens: Tokens) throws {
        try storage.setString(tokens.accessToken, account: Self.accessAccount)
        try storage.setString(tokens.refreshToken, account: Self.refreshAccount)
        try storage.setString(String(tokens.accessExpiresAt.timeIntervalSince1970),
                              account: Self.expiryAccount)
        if let refreshExpiresAt = tokens.refreshExpiresAt {
            try storage.setString(String(refreshExpiresAt.timeIntervalSince1970),
                                  account: Self.refreshExpiryAccount)
        } else {
            try storage.delete(account: Self.refreshExpiryAccount)
        }
    }

    // MARK: - Wire format

    private struct TokenResponse: Decodable {
        let access_token: String
        let refresh_token: String?
        let expires_in: Int?
        let refresh_token_expires_in: Int?
        let token_type: String?

        enum CodingKeys: String, CodingKey {
            case access_token
            case refresh_token
            case expires_in
            case refresh_token_expires_in
            case token_type
        }
    }

    private struct OAuthErrorResponse: Decodable {
        let error: String?
        let error_description: String?
    }
}
