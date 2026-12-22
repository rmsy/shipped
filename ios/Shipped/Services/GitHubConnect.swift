// GitHubConnect.swift
import Foundation
import AuthenticationServices
import UIKit
import SharedKit

/// Shipped's GitHub App, as the connect step opens it: this build's
/// environment's (`BackendEnvironment`).
enum GitHubApp {
    static let slug = BackendEnvironment.current.gitHubApp.slug
    /// The App's OAuth client ID. Public: it is in the URL the user sees.
    /// The Worker holds the secret.
    static let clientID = BackendEnvironment.current.gitHubApp.clientID
    static let callbackScheme = "shipped"
    static let redirectURI = "shipped://oauth-callback"

    /// Installs the App, or picks its repos if it is already installed.
    /// `state` comes back with the redirect.
    static func installURL(state: String) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "github.com"
        components.path = "/apps/\(slug)/installations/new"
        components.queryItems = [URLQueryItem(name: "state", value: state)]
        return components.url ?? URL(fileURLWithPath: "/")
    }

    /// Shipped's own sign-in, with PKCE. `login` suggests the account to
    /// sign in as; `selectAccount` lets the user pick another account than
    /// the one GitHub is signed in as.
    static func authorizeURL(state: String, challenge: String, login: String? = nil,
                             selectAccount: Bool = false) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "github.com"
        components.path = "/login/oauth/authorize"
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
        ]
        if let login {
            components.queryItems?.append(URLQueryItem(name: "login", value: login))
        }
        if selectAccount {
            components.queryItems?.append(URLQueryItem(name: "prompt", value: "select_account"))
        }
        return components.url ?? URL(fileURLWithPath: "/")
    }
}

/// Opens a GitHub page in the system's web sheet and returns the URL it
/// finishes on. `SystemWebSignIn` outside tests.
@MainActor
protocol WebSignIn {
    /// Throws `WebSignInError.cancelled` when the user closes the sheet.
    func open(_ url: URL, callbackScheme: String) async throws -> URL
}

enum WebSignInError: Error, Equatable {
    case cancelled
    /// The sheet couldn't be shown.
    case notStarted
}

/// Connects a GitHub account in one step: installs the GitHub App (or
/// picks its repos), runs Shipped's own sign-in with its PKCE and state
/// checks, and links the account with the Worker. The account's link key
/// goes into iCloud Keychain for the user's other devices, the GitHub
/// token stays on this device, and the account is written to the synced
/// settings. Then this device registers for its commits.
///
/// GitHub is linked only to read commits: it is never the user's identity.
@MainActor
struct GitHubConnect {
    enum Outcome: Equatable {
        case connected(LinkedAccount)
        /// The account was already linked here: nothing changed.
        case alreadyLinked(LinkedAccount)
        case cancelled
        /// The account reaches no installation of the App.
        case appNotInstalled
        case failed(Failure)
    }

    /// Why connecting failed, for the screen to say.
    enum Failure: Error, Equatable {
        /// No connection, to GitHub or to Shipped.
        case offline
        /// GitHub refused the sign-in.
        case gitHubRefused
        /// The sign-in came back wrong (its state didn't match, or no
        /// code): it may not have been this app's.
        case signInFailed
        /// Reauthorizing signed in as another account than the one asked
        /// for.
        case otherAccount
        /// Too many tries: wait a little.
        case tryLater
        case server
        /// Linked, but this device couldn't keep the key or the settings.
        case notSaved
        /// The account to reauthorize is no longer linked.
        case notLinked
    }

    let web: WebSignIn
    /// Exchanges a sign-in's code and verifier for tokens.
    let exchange: @Sendable (_ code: String, _ verifier: String) async throws -> Tokens
    /// The GitHub account an access token belongs to, asked of GitHub.
    let signedInUser: @Sendable (_ accessToken: String) async throws -> GitHubUserID
    /// Connects with the link keys this device holds (#317).
    let connectAccount: @Sendable (ConnectRequest, [LinkKey]) async throws -> ConnectResponse
    let refreshAccount: @Sendable (GitHubUserID, RefreshRequest, LinkKey) async throws -> RefreshResponse
    let removeAccount: @Sendable (GitHubUserID) async -> AccountRemoval.Outcome
    let keys: LinkKeyStoring
    /// The token manager that keeps an account's GitHub tokens here.
    let tokenManager: @Sendable (GitHubUserID) -> TokenManager
    let store: () throws -> SharedStore
    /// Called after this device's keys changed, to register again.
    let keysChanged: () -> Void
    let now: () -> Date

    /// The connect step for the app, with its Worker client.
    static func live(client: WorkerClient) -> GitHubConnect {
        let tokens = GitHubTokenStore()
        return GitHubConnect(
            web: SystemWebSignIn(),
            exchange: { code, verifier in
                try await TokenManager(storage: InMemoryTokenStorage(), workerBaseURL: client.baseURL,
                                       authorizer: client.authorizer)
                    .exchangeCode(code: code, codeVerifier: verifier, redirectURI: GitHubApp.redirectURI)
            },
            signedInUser: { token in
                try await GitHubClient(tokenProvider: { token }).fetchUser().id
            },
            connectAccount: { try await client.connect($0, linkKeys: $1) },
            refreshAccount: { try await client.refresh(account: $0, $1, linkKey: $2) },
            removeAccount: { account in
                guard let store = try? SharedStore.open() else { return .notSaved }
                return await AccountRemoval(client: client, store: store).run(account, now: Date())
            },
            keys: LinkKeyStore(),
            tokenManager: { tokens.manager(for: $0, client: client) },
            store: { try SharedStore.open() },
            keysChanged: { PushRegistration.shared.keysChanged() },
            now: Date.init
        )
    }

    // MARK: - Connect

    /// Installs the App, signs in and links the account.
    func connect() async -> Outcome {
        let installState = PKCE.randomState()
        do {
            let callback = try await web.open(GitHubApp.installURL(state: installState),
                                              callbackScheme: GitHubApp.callbackScheme)
            try Self.checkInstall(callback, state: installState)
        } catch {
            return Self.outcome(for: error)
        }

        // Adding another account: let the user pick it, rather than the one
        // GitHub is signed in as.
        let anyLinked = (try? store().read(.settings)).map { !LinkedAccounts.linked($0).isEmpty } ?? false
        do {
            let signedIn = try await signIn(login: nil, selectAccount: anyLinked)
            // The key this device holds for the account signed in goes with
            // it, so connecting an account that already works here makes no
            // key nobody holds (#317). None if GitHub or the keychain can't
            // say: the Worker then makes a new key, as it always did.
            let account = try? await signedInUser(signedIn.accessToken)
            // Linking again an account the settings mark removed: the Worker
            // finishes that removal first, so a key a device that hasn't
            // caught up still holds can't remove it again (#419). No key goes
            // with it: this link gets a new one.
            var afterRemoval = false
            if let account, let settings = try? store().read(.settings) {
                afterRemoval = LinkedAccounts.removedAt(account, in: settings) != nil
            }
            let held = afterRemoval ? nil : account.flatMap { try? keys.key(for: $0) }
            let request = ConnectRequest(githubToken: signedIn.accessToken, afterRemoval: afterRemoval ? true : nil)
            let response = try await connectAccount(request, held.map { [$0] } ?? [])
            // A new key: this device had none for the account that worked.
            if let key = response.linkKey {
                return try await save(response.account, key: key, tokens: signedIn)
            }
            // The Worker found the account's own key in the one sent, so it
            // made none: the key here stays.
            guard held != nil, account == response.account.id else { throw Failure.notSaved }
            if let entry = (try? store().read(.settings)).flatMap({ LinkedAccounts.entry(response.account.id, in: $0) }),
               entry.state == .active {
                // Linked and working here: only this device's token is new.
                try? await tokenManager(entry.id).store(signedIn)
                return .alreadyLinked(entry)
            }
            // Linked again here, or for the first time on this device with a
            // key iCloud Keychain brought: register for its commits.
            let outcome = try await save(response.account, key: nil, tokens: signedIn)
            keysChanged()
            return outcome
        } catch {
            return Self.outcome(for: error)
        }
    }

    // MARK: - Reauthorize

    /// Runs the same sign-in for `account`, already linked, so this device
    /// gets its own GitHub token and, if it has none that works, a link
    /// key. The other devices keep theirs. Never part of setup.
    func reauthorize(_ account: GitHubUserID) async -> Outcome {
        guard let linked = (try? store().read(.settings)).flatMap({ LinkedAccounts.entry(account, in: $0) }) else {
            // Removed meanwhile: connecting is the way back.
            return .failed(.notLinked)
        }
        do {
            let signedIn = try await signIn(login: linked.login, selectAccount: true)
            // Signed in as another account: stop before the Worker hears
            // of it, so nothing is linked by mistake.
            guard try await signedInUser(signedIn.accessToken) == account else { return .failed(.otherAccount) }
            let request = RefreshRequest(githubToken: signedIn.accessToken)
            if let key = try? keys.key(for: account) {
                do {
                    // The key works: GitHub vouches for the token, and the
                    // key stays as it is.
                    let response = try await refreshAccount(account, request, key)
                    return try await save(response.account, key: nil, tokens: signedIn)
                } catch WorkerError.worker(let body, _) where body.code == .badLinkKey {
                    // The key here no longer works: get a new one below.
                }
            }
            // This device has no key for the account that works, so it sends
            // none and gets a new one.
            let response = try await connectAccount(ConnectRequest(githubToken: signedIn.accessToken), [])
            guard response.account.id == account else { return .failed(.otherAccount) }
            guard let key = response.linkKey else { throw Failure.server }
            return try await save(response.account, key: key, tokens: signedIn)
        } catch {
            return Self.outcome(for: error)
        }
    }

    // MARK: - Remove

    /// Removes `account` everywhere, asking nothing (`AccountRemoval`), and
    /// stops this device's pushes for it.
    func remove(_ account: GitHubUserID) async -> AccountRemoval.Outcome {
        let outcome = await removeAccount(account)
        switch outcome {
        case .removed, .notSaved: keysChanged()
        case .failed, .keychainUnavailable: break
        }
        return outcome
    }

    // MARK: - Steps

    /// Shipped's sign-in: a PKCE challenge and a random state, checked when
    /// GitHub sends the user back, then the code exchanged for tokens.
    private func signIn(login: String?, selectAccount: Bool) async throws -> Tokens {
        let verifier = PKCE.generateVerifier()
        let state = PKCE.randomState()
        let url = GitHubApp.authorizeURL(state: state, challenge: PKCE.challenge(for: verifier), login: login,
                                         selectAccount: selectAccount)
        let callback = try await web.open(url, callbackScheme: GitHubApp.callbackScheme)
        let code = try Self.code(from: callback, state: state)
        return try await exchange(code, verifier)
    }

    /// Keeps what a connect or refresh answered: the link key (when there
    /// is a new one) in iCloud Keychain, the token on this device, and the
    /// account in the synced settings.
    private func save(_ account: WireAccount, key: LinkKey?, tokens signedIn: Tokens) async throws -> Outcome {
        do {
            let store = try store()
            if let key {
                try keys.save(key, for: account.id)
            }
            // Commits count without a token, so one that can't be kept is
            // not a failure: this device can reauthorize later.
            try? await tokenManager(account.id).store(signedIn)

            let device = try store.read(.deviceSetup).deviceID
            let now = now()
            let entry = try store.update(.settings) { settings in
                LinkedAccounts.connected(account, by: device, at: now, in: &settings)
            }
            if key != nil { keysChanged() }
            return .connected(entry)
        } catch {
            throw Failure.notSaved
        }
    }

    // MARK: - Callbacks

    /// The App's redirect after it was installed or its repos changed.
    /// GitHub sends the state back when the install page was given one.
    static func checkInstall(_ callback: URL, state: String) throws {
        let items = queryItems(callback)
        if items["error"] != nil { throw WebSignInError.cancelled }
        if let returned = items["state"], returned != state { throw Failure.signInFailed }
    }

    /// The sign-in's code, once its state matches the one sent.
    static func code(from callback: URL, state: String) throws -> String {
        let items = queryItems(callback)
        if items["error"] == "access_denied" { throw WebSignInError.cancelled }
        guard items["state"] == state, let code = items["code"], !code.isEmpty else { throw Failure.signInFailed }
        return code
    }

    private static func queryItems(_ url: URL) -> [String: String] {
        var items: [String: String] = [:]
        for item in URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [] {
            items[item.name] = item.value ?? ""
        }
        return items
    }

    /// What an error along the way means for the user.
    static func outcome(for error: Error) -> Outcome {
        switch error {
        case WebSignInError.cancelled:
            return .cancelled
        case WebSignInError.notStarted:
            return .failed(.signInFailed)
        case let failure as Failure:
            return .failed(failure)
        case let error as WorkerError:
            switch error.code {
            case nil: return .failed(.offline)
            case .appNotInstalled?: return .appNotInstalled
            case .githubTokenInvalid?, .needsReconnect?: return .failed(.gitHubRefused)
            case .rateLimited?: return .failed(.tryLater)
            default: return .failed(.server)
            }
        case is TokenManagerError, GitHubClientError.unauthorized:
            return .failed(.gitHubRefused)
        case is URLError:
            return .failed(.offline)
        default:
            return .failed(.server)
        }
    }
}

/// The system's web sheet, sharing Safari's GitHub sign-in so a user
/// already signed in isn't asked again.
@MainActor
final class SystemWebSignIn: NSObject, WebSignIn, ASWebAuthenticationPresentationContextProviding {
    /// Kept while the sheet is up.
    private var session: ASWebAuthenticationSession?

    func open(_ url: URL, callbackScheme: String) async throws -> URL {
        defer { session = nil }
        return try await withCheckedThrowingContinuation { continuation in
            // A session that fails to start may also call its handler, so
            // only the first answer counts.
            let finish = ResumeOnce(continuation)
            let session = ASWebAuthenticationSession(url: url, callback: .customScheme(callbackScheme)) { url, error in
                let result: Result<URL, Error>
                if let url {
                    result = .success(url)
                } else if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    result = .failure(WebSignInError.cancelled)
                } else {
                    result = .failure(error ?? WebSignInError.cancelled)
                }
                finish(result)
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.session = session
            if !session.start() {
                finish(.failure(WebSignInError.notStarted))
            }
        }
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first(where: \.isKeyWindow) ?? ASPresentationAnchor()
        }
    }
}

/// Resumes a continuation with the first result it is given, and ignores
/// the rest.
private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URL, Error>?

    init(_ continuation: CheckedContinuation<URL, Error>) {
        self.continuation = continuation
    }

    func callAsFunction(_ result: Result<URL, Error>) {
        let continuation = lock.withLock {
            defer { self.continuation = nil }
            return self.continuation
        }
        continuation?.resume(with: result)
    }
}
