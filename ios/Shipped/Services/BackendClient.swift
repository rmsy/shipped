// BackendClient.swift
import Foundation
import SharedKit

/// Thin HTTP client against the Cloudflare Worker.
public struct BackendClient: Sendable {
    public static let baseURL = URL(string: "https://shipped.rmsy.workers.dev")!

    private let authorizer: RequestAuthorizer?

    public init(authorizer: RequestAuthorizer? = nil) {
        self.authorizer = authorizer
    }

    public func registerDevice(apnsToken: String,
                               installationIds: [Int],
                               githubToken: String?) async throws {
        struct Body: Encodable {
            let apns_token: String
            let installation_ids: [Int]
        }
        var req = URLRequest(url: Self.baseURL.appendingPathComponent("device/register"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let githubToken {
            req.setValue("Bearer \(githubToken)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = try JSONEncoder().encode(Body(apns_token: apnsToken, installation_ids: installationIds))
        await authorizer?(&req)
        _ = try await URLSession.shared.data(for: req)
    }

    public func unregisterDevice(apnsToken: String) async throws {
        var req = URLRequest(url: Self.baseURL.appendingPathComponent("device/\(apnsToken)"))
        req.httpMethod = "DELETE"
        await authorizer?(&req)
        _ = try await URLSession.shared.data(for: req)
    }
}
