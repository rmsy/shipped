// AppCheckTokenShare.swift
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The app's App Check token, as it was last handed one.
struct SharedAppCheckToken: Codable, Equatable, Sendable {
    var token: String
    var expiresAt: Date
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
    /// The header the Worker reads the token from.
    public static let header = "X-Firebase-AppCheck"
    static let items = KeychainItems(service: "me.isaacmoore.shipped.app-check",
                                     accessGroup: KeychainItems.sharedAccessGroup, reach: .thisDevice)
    static let account = "token"
    /// A token with less than this left isn't sent: the Worker would
    /// likely refuse it by the time it arrived.
    static let margin: TimeInterval = 30

    /// The app's and the extensions' own, in the keychain.
    public static let shared = AppCheckTokenShare(read: { try items.data(account: account) },
                                                  write: { try items.set($0, account: account) })

    let read: @Sendable () throws -> Data?
    let write: @Sendable (Data) throws -> Void
    /// What this process last saved, so the same token isn't written again
    /// for every call the app makes.
    private let saved = Locked<SharedAppCheckToken?>(nil)

    init(read: @escaping @Sendable () throws -> Data?, write: @escaping @Sendable (Data) throws -> Void) {
        self.read = read
        self.write = write
    }

    /// Keeps the token App Check just handed the app. A failed save is
    /// tried again with the next token or the next call: the shield's
    /// button then asks the Worker nothing, as when there is no token.
    public func save(_ token: String, expiresAt: Date) {
        let token = SharedAppCheckToken(token: token, expiresAt: expiresAt)
        guard saved.withLock({ $0 }) != token,
              let data = try? ContractCoding.modelEncoder().encode(token) else { return }
        guard (try? write(data)) != nil else { return }
        saved.withLock { $0 = token }
    }

    /// The saved token, if it still has time left at `now`.
    func current(at now: Date = Date()) -> SharedAppCheckToken? {
        guard let data = try? read(),
              let token = try? ContractCoding.decoder().decode(SharedAppCheckToken.self, from: data),
              token.expiresAt.timeIntervalSince(now) > Self.margin else { return nil }
        return token
    }

    /// A Worker client that sends the saved token; `nil` when there is none
    /// with time left, so that a caller asks the Worker nothing rather than
    /// be refused.
    public func workerClient(baseURL: URL = BackendEnvironment.current.workerURL,
                             at now: Date = Date()) -> WorkerClient? {
        guard let token = current(at: now)?.token else { return nil }
        return WorkerClient(baseURL: baseURL, authorizer: { request in
            request.setValue(token, forHTTPHeaderField: Self.header)
        })
    }
}
