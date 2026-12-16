// GitHubClient.swift
import Foundation

public struct GitHubUser: Codable, Sendable, Equatable {
    public let login: String
    public let id: Int
    public let name: String?
}

public enum GitHubClientError: Error, Equatable {
    case unauthorized
    case rateLimited(retryAfter: TimeInterval?)
    case http(status: Int, body: String?)
    case decoding(String)
    case invalidURL
}

/// Minimal async client over the REST v3 endpoints we actually need.
public actor GitHubClient {
    public static let defaultBaseURL = URL(string: "https://api.github.com")!

    private let baseURL: URL
    private let session: URLSession
    private let tokenProvider: @Sendable () async throws -> String?
    private let onUnauthorized: (@Sendable () async throws -> String?)?

    public init(baseURL: URL = GitHubClient.defaultBaseURL,
                session: URLSession = .shared,
                tokenProvider: @escaping @Sendable () async throws -> String?,
                onUnauthorized: (@Sendable () async throws -> String?)? = nil) {
        self.baseURL = baseURL
        self.session = session
        self.tokenProvider = tokenProvider
        self.onUnauthorized = onUnauthorized
    }

    public func fetchUser() async throws -> GitHubUser {
        try await getJSON(path: "/user")
    }

    /// Returns the numeric installation ids of the GitHub App installations
    /// the authenticated user can access.
    public func fetchInstallationIds() async throws -> [Int] {
        let response: InstallationsResponse = try await getJSON(path: "/user/installations?per_page=100")
        return response.installations.map(\.id)
    }

    private func getJSON<T: Decodable>(path: String) async throws -> T {
        let initialToken = try await tokenProvider()
        do {
            return try await performGet(path: path, token: initialToken)
        } catch GitHubClientError.unauthorized {
            guard let onUnauthorized else { throw GitHubClientError.unauthorized }
            let refreshed = try await onUnauthorized()
            guard let refreshed, !refreshed.isEmpty else {
                throw GitHubClientError.unauthorized
            }
            return try await performGet(path: path, token: refreshed)
        }
    }

    private func performGet<T: Decodable>(path: String, token: String?) async throws -> T {
        guard let url = URL(string: path, relativeTo: baseURL) else {
            throw GitHubClientError.invalidURL
        }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        req.setValue("Shipped/0.1 (iOS)", forHTTPHeaderField: "User-Agent")
        if let token, !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw GitHubClientError.http(status: -1, body: nil)
        }
        switch http.statusCode {
        case 200..<300:
            do {
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                decoder.keyDecodingStrategy = .convertFromSnakeCase
                return try decoder.decode(T.self, from: data)
            } catch {
                throw GitHubClientError.decoding(String(describing: error))
            }
        case 401, 403:
            // 403 with X-RateLimit-Remaining:0 means rate-limit, not auth.
            if http.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0" {
                let reset = http.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap(Double.init)
                let retryAfter = reset.map { $0 - Date().timeIntervalSince1970 }
                throw GitHubClientError.rateLimited(retryAfter: retryAfter)
            }
            throw GitHubClientError.unauthorized
        case 429:
            let ra = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
            throw GitHubClientError.rateLimited(retryAfter: ra)
        default:
            throw GitHubClientError.http(status: http.statusCode, body: String(data: data, encoding: .utf8))
        }
    }

    // MARK: - REST payload shapes

    private struct InstallationsResponse: Decodable {
        let installations: [Installation]
        struct Installation: Decodable { let id: Int }
    }
}
