// AppCheckTokenShare.swift
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The app's App Check token, as it was last handed one.
public struct SharedAppCheckToken: Codable, Equatable, Sendable {
    public var token: String
    public var expiresAt: Date

    public init(token: String, expiresAt: Date) {
        self.token = token
        self.expiresAt = expiresAt
    }
}

/// Lends the app's App Check token to the shield's button (#553). Every
/// Worker route needs a token, only Firebase can mint one, and the shield's
/// extension can't link Firebase under its memory cap. So the app saves
/// each token it is handed, and the button sends that one until it expires.
///
/// The token is a keychain item for this device only, in the access group
/// the app and its extensions share. It is never synced and never written
/// to the app group's files.
public struct AppCheckTokenShare: Sendable {
    public static let service = "me.isaacmoore.shipped.app-check"
    static let account = "token"
    /// The header the Worker reads the token from.
    static let header = "X-Firebase-AppCheck"
    /// A token with less than this left isn't sent: the Worker would
    /// likely refuse it by the time it arrived.
    static let margin: TimeInterval = 30

    /// The app's and the extensions' own.
    public static let shared = AppCheckTokenShare()

    let read: @Sendable () throws -> Data?
    let write: @Sendable (Data) throws -> Void
    /// What this process last saved, so the same token isn't written again
    /// for every call the app makes.
    private let saved = Locked<SharedAppCheckToken?>(nil)

    /// `accessGroup` is `nil` only in tests, which run unsigned.
    public init(accessGroup: String? = KeychainItems.sharedAccessGroup) {
        let items = Self.items(accessGroup: accessGroup)
        self.init(read: { try items.data(account: Self.account) },
                  write: { try items.set($0, account: Self.account) })
    }

    init(read: @escaping @Sendable () throws -> Data?, write: @escaping @Sendable (Data) throws -> Void) {
        self.read = read
        self.write = write
    }

    static func items(accessGroup: String?) -> KeychainItems {
        KeychainItems(service: service, accessGroup: accessGroup, reach: .thisDevice)
    }

    /// Keeps the token App Check just handed the app. A failed save is
    /// tried again with the next token or the next call: the shield's
    /// button then asks the Worker nothing, as when there is no token.
    public func save(_ token: String, expiresAt: Date) {
        let token = SharedAppCheckToken(token: token, expiresAt: expiresAt)
        guard saved.withLock({ $0 }) != token, let data = try? JSONEncoder().encode(token) else { return }
        guard (try? write(data)) != nil else { return }
        saved.withLock { $0 = token }
    }

    /// The saved token, if it still has time left at `now`.
    public func current(at now: Date = Date()) -> SharedAppCheckToken? {
        guard let data = try? read(), let token = try? JSONDecoder().decode(SharedAppCheckToken.self, from: data),
              token.expiresAt.timeIntervalSince(now) > Self.margin else { return nil }
        return token
    }

    /// A Worker client that sends the saved token; `nil` when there is none
    /// with time left, so that a caller asks the Worker nothing rather than
    /// be refused.
    public func workerClient(baseURL: URL = BackendEnvironment.current.workerURL, at now: Date = Date(),
                             transport: @escaping WorkerClient.Transport = { try await URLSession.shared.data(for: $0) })
        -> WorkerClient? {
        guard let token = current(at: now)?.token else { return nil }
        return WorkerClient(baseURL: baseURL, authorizer: { request in
            request.setValue(token, forHTTPHeaderField: Self.header)
        }, transport: transport)
    }
}
