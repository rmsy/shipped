// GitHubConnectTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// The connect step, with the web sheet and the Worker faked: each outcome,
/// what is kept where, and reauthorizing on another device.
@MainActor
final class GitHubConnectTests: XCTestCase {
    private let isaac = WireAccount(id: 406_387, login: "rmsy", state: .active)
    private let now = Date(timeIntervalSince1970: 1_797_400_000)

    private var directory: URL!
    private var store: SharedStore!
    private var web: FakeWeb!
    private var keys: MemoryLinkKeys!
    private var tokens: MemoryTokens!
    private var worker: WorkerCalls!
    private var keysChanged = 0
    /// What the Worker answers to connect and refresh.
    private var connectAnswer: Result<ConnectResponse, Error> = .failure(WorkerError.unreachable)
    private var refreshAnswer: Result<RefreshResponse, Error> = .failure(WorkerError.unreachable)
    private var exchangeError: Error?
    /// Whose token the sign-in gave, as GitHub says.
    private var signedInAs: Result<GitHubUserID, Error> = .failure(URLError(.notConnectedToInternet))

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GitHubConnectTests-\(UUID().uuidString)", isDirectory: true)
        store = try SharedStore.open(directory: directory)
        web = FakeWeb()
        keys = MemoryLinkKeys()
        tokens = MemoryTokens()
        worker = WorkerCalls()
        connectAnswer = .success(ConnectResponse(account: isaac, linkKey: try key("a")))
        refreshAnswer = .success(RefreshResponse(account: isaac))
        signedInAs = .success(isaac.id)
    }

    override func tearDownWithError() throws {
        if let directory { try? FileManager.default.removeItem(at: directory) }
        try super.tearDownWithError()
    }

    private func key(_ letter: Character) throws -> LinkKey {
        try XCTUnwrap(LinkKey(rawValue: String(repeating: letter, count: 43)))
    }

    private func connect() -> GitHubConnect {
        let connectAnswer = connectAnswer, refreshAnswer = refreshAnswer, exchangeError = exchangeError
        let signedInAs = signedInAs
        let tokens: MemoryTokens = tokens
        let workerURL = URL(fileURLWithPath: "/worker")
        let expires = now.addingTimeInterval(8 * 60 * 60)
        return GitHubConnect(
            web: web,
            exchange: { code, verifier in
                if let exchangeError { throw exchangeError }
                XCTAssertEqual(code, "the-code")
                XCTAssertGreaterThanOrEqual(verifier.count, 43)
                return Tokens(accessToken: "ghu_\(code)", refreshToken: "ghr_1", accessExpiresAt: expires,
                              refreshExpiresAt: nil)
            },
            signedInUser: { token in
                XCTAssertEqual(token, "ghu_the-code")
                return try signedInAs.get()
            },
            connectAccount: { [worker] request, keys in
                worker?.record(connect: request, keys: keys)
                return try connectAnswer.get()
            },
            refreshAccount: { [worker] account, _, key in
                worker?.record(refresh: account, key)
                return try refreshAnswer.get()
            },
            removeAccount: { _ in .removed },
            keys: keys,
            tokenManager: { TokenManager(storage: tokens.storage(for: $0), workerBaseURL: workerURL) },
            store: { [store] in try XCTUnwrap(store) },
            keysChanged: { [weak self] in self?.keysChanged += 1 },
            now: { [now] in now }
        )
    }

    private func settings() throws -> UserSettings { try store.read(.settings) }

    private func link(_ account: WireAccount, by device: UUID = UUID()) throws {
        try store.update(.settings) { settings in
            _ = LinkedAccounts.connected(account, by: device, at: Date(timeIntervalSince1970: 1_790_000_000),
                                         in: &settings)
        }
    }

    /// Marks Isaac's account removed, as another device would.
    private func removeIsaac() throws {
        try store.update(.settings) { settings in
            _ = LinkedAccounts.removed(isaac.id, at: Date(timeIntervalSince1970: 1_790_000_100), in: &settings)
        }
    }

    // MARK: Connect

    func testConnectInstallsTheAppThenSignsInAndLinksTheAccount() async throws {
        let outcome = await connect().connect()

        let device = try store.read(.deviceSetup).deviceID
        let entry = try XCTUnwrap(settings().accounts.first)
        XCTAssertEqual(outcome, .connected(entry))
        XCTAssertEqual(entry.id, isaac.id)
        XCTAssertEqual(entry.login, "rmsy")
        XCTAssertEqual(entry.connectedBy, device)
        XCTAssertEqual(entry.linkedAt, now)

        XCTAssertEqual(web.opened.map(\.path), ["/apps/\(GitHubApp.slug)/installations/new", "/login/oauth/authorize"])
        let authorize = try XCTUnwrap(web.opened.last)
        XCTAssertEqual(authorize.queryValue("client_id"), GitHubApp.clientID)
        XCTAssertEqual(authorize.queryValue("redirect_uri"), "shipped://oauth-callback")
        XCTAssertEqual(authorize.queryValue("code_challenge_method"), "S256")
        XCTAssertNotNil(authorize.queryValue("code_challenge"))
        XCTAssertNil(authorize.queryValue("prompt"), "the first account: no account picker")

        XCTAssertEqual(worker.connected, [ConnectRequest(githubToken: "ghu_the-code")])
        XCTAssertEqual(worker.connectKeys, [[]], "no key held here")
        XCTAssertEqual(try keys.key(for: isaac.id), try key("a"))
        XCTAssertEqual(try tokens.storage(for: isaac.id).getString(account: TokenManager.accessAccount), "ghu_the-code")
        XCTAssertEqual(keysChanged, 1, "registers for the account's commits")
    }

    func testAddingAnotherAccountLetsTheUserPickIt() async throws {
        try link(WireAccount(id: 1, login: "work", state: .active))

        _ = await connect().connect()

        XCTAssertEqual(web.opened.last?.queryValue("prompt"), "select_account")
    }

    func testCancellingTheInstallStopsThere() async throws {
        web.answers = [.failure(WebSignInError.cancelled)]

        let outcome = await connect().connect()

        XCTAssertEqual(outcome, .cancelled)
        XCTAssertEqual(web.opened.count, 1)
        XCTAssertTrue(worker.connected.isEmpty)
        XCTAssertTrue(try settings().accounts.isEmpty)
    }

    func testCancellingTheSignInChangesNothing() async throws {
        web.answers = [.echo, .failure(WebSignInError.cancelled)]
        let outcome = await connect().connect()
        XCTAssertEqual(outcome, .cancelled)
        XCTAssertTrue(worker.connected.isEmpty)
    }

    func testDenyingOnGitHubIsCancelling() async throws {
        web.answers = [.echo, .url("shipped://oauth-callback?error=access_denied&state=x")]
        let outcome = await connect().connect()
        XCTAssertEqual(outcome, .cancelled)
    }

    func testASignInWhoseStateDoesNotMatchIsRefused() async throws {
        web.answers = [.echo, .url("shipped://oauth-callback?code=the-code&state=someone-elses")]

        let outcome = await connect().connect()

        XCTAssertEqual(outcome, .failed(.signInFailed))
        XCTAssertTrue(worker.connected.isEmpty, "the code is never exchanged or sent")
    }

    func testAnInstallRedirectWithAnotherStateIsRefused() async throws {
        web.answers = [.url("shipped://github-installed?installation_id=1&setup_action=install&state=other")]
        let outcome = await connect().connect()
        XCTAssertEqual(outcome, .failed(.signInFailed))
        XCTAssertEqual(web.opened.count, 1)
    }

    func testTheAppNotInstalledAnywhereIsItsOwnOutcome() async throws {
        connectAnswer = .failure(WorkerError.worker(ErrorBody(code: .appNotInstalled), status: 422))

        let outcome = await connect().connect()

        XCTAssertEqual(outcome, .appNotInstalled)
        XCTAssertNil(try keys.key(for: isaac.id))
        XCTAssertTrue(try settings().accounts.isEmpty)
    }

    func testFailuresCarryAReasonTheScreenCanShow() async throws {
        connectAnswer = .failure(WorkerError.unreachable)
        let offline = await connect().connect()
        XCTAssertEqual(offline, .failed(.offline))

        connectAnswer = .failure(WorkerError.worker(ErrorBody(code: .githubTokenInvalid), status: 401))
        let refused = await connect().connect()
        XCTAssertEqual(refused, .failed(.gitHubRefused))

        connectAnswer = .failure(WorkerError.worker(ErrorBody(code: .rateLimited, retryAfter: 60), status: 429))
        let busy = await connect().connect()
        XCTAssertEqual(busy, .failed(.tryLater))

        connectAnswer = .failure(WorkerError.worker(ErrorBody(code: .internal), status: 500))
        let server = await connect().connect()
        XCTAssertEqual(server, .failed(.server))

        exchangeError = TokenManagerError.oauthError(code: "bad_verification_code", description: nil)
        let badCode = await connect().connect()
        XCTAssertEqual(badCode, .failed(.gitHubRefused))

        exchangeError = URLError(.notConnectedToInternet)
        let noNetwork = await connect().connect()
        XCTAssertEqual(noNetwork, .failed(.offline))

        XCTAssertTrue(try settings().accounts.isEmpty)
        XCTAssertEqual(keysChanged, 0)
    }

    func testAnAccountAlreadyLinkedHereChangesNothing() async throws {
        try link(isaac)
        try keys.save(try key("z"), for: isaac.id)
        // The Worker found the key this device sent, so it made none.
        connectAnswer = .success(ConnectResponse(account: isaac, linkKey: nil))
        let before = try settings()

        let outcome = await connect().connect()

        XCTAssertEqual(outcome, .alreadyLinked(try XCTUnwrap(before.accounts.first)))
        XCTAssertEqual(worker.connectKeys, [[try key("z")]], "sends the key it holds")
        XCTAssertEqual(try settings(), before)
        XCTAssertEqual(try keys.key(for: isaac.id), try key("z"))
        XCTAssertEqual(try tokens.accounts(), [isaac.id], "this device keeps the token it signed in for")
        XCTAssertEqual(keysChanged, 0)
    }

    func testALinkedAccountWhoseKeyNoLongerWorksTakesTheNewKey() async throws {
        try link(isaac)
        try keys.save(try key("z"), for: isaac.id)

        // The Worker didn't know the key sent, so it made a new one.
        let outcome = await connect().connect()

        guard case .connected = outcome else { return XCTFail("expected connected, got \(outcome)") }
        XCTAssertEqual(try keys.key(for: isaac.id), try key("a"))
        XCTAssertEqual(keysChanged, 1)
    }

    func testLinkingARemovedAccountAgainFinishesTheRemovalAndTakesANewKey() async throws {
        try link(isaac)
        try removeIsaac()
        try keys.save(try key("z"), for: isaac.id)

        let outcome = await connect().connect()

        guard case .connected(let entry) = outcome else { return XCTFail("expected connected, got \(outcome)") }
        XCTAssertEqual(worker.connected, [ConnectRequest(githubToken: "ghu_the-code", afterRemoval: true)])
        XCTAssertEqual(worker.connectKeys, [[]], "the old key doesn't stand in for a new one")
        XCTAssertNil(entry.removedAt)
        XCTAssertEqual(entry.linkedAt, now)
        XCTAssertEqual(try keys.key(for: isaac.id), try key("a"))
        XCTAssertEqual(keysChanged, 1)
    }

    func testLinkingARemovedAccountAgainNeedsANewKey() async throws {
        try link(isaac)
        try removeIsaac()
        try keys.save(try key("z"), for: isaac.id)
        connectAnswer = .success(ConnectResponse(account: isaac, linkKey: nil))

        let outcome = await connect().connect()

        XCTAssertEqual(outcome, .failed(.notSaved))
        XCTAssertNotNil(try settings().accounts.first?.removedAt)
    }

    func testOnlyARemovedAccountIsLinkedAfterItsRemoval() async throws {
        try link(isaac)
        _ = await connect().connect()
        try removeIsaac()
        signedInAs = .failure(URLError(.notConnectedToInternet))
        _ = await connect().connect()

        XCTAssertEqual(worker.connected.map(\.afterRemoval), [nil, nil],
                       "linked, then removed but GitHub couldn't say who signed in")
    }

    func testConnectSendsOnlyTheSignedInAccountsKey() async throws {
        try link(WireAccount(id: 5, login: "five", state: .active))
        try keys.save(try key("f"), for: 5)
        try keys.save(try key("z"), for: isaac.id)

        _ = await connect().connect()

        XCTAssertEqual(worker.connectKeys, [[try key("z")]])
    }

    func testConnectWhenGitHubCannotSayWhoSignedInSendsNoKeyAndGetsANewOne() async throws {
        try link(isaac)
        try keys.save(try key("z"), for: isaac.id)
        signedInAs = .failure(URLError(.notConnectedToInternet))

        let outcome = await connect().connect()

        guard case .connected = outcome else { return XCTFail("expected connected, got \(outcome)") }
        XCTAssertEqual(worker.connectKeys, [[]])
        XCTAssertEqual(try keys.key(for: isaac.id), try key("a"))
    }

    func testAKeyIniCloudKeychainBeforeTheSettingsArriveIsKept() async throws {
        try keys.save(try key("z"), for: isaac.id)
        connectAnswer = .success(ConnectResponse(account: isaac, linkKey: nil))

        let outcome = await connect().connect()

        guard case .connected(let entry) = outcome else { return XCTFail("expected connected, got \(outcome)") }
        XCTAssertEqual(entry.id, isaac.id)
        XCTAssertEqual(try keys.key(for: isaac.id), try key("z"))
        XCTAssertEqual(try tokens.accounts(), [isaac.id])
        XCTAssertEqual(keysChanged, 1, "registers for the account's commits")
    }

    func testAnAnswerWithoutAKeyWhenThisDeviceHoldsNoneFails() async throws {
        connectAnswer = .success(ConnectResponse(account: isaac, linkKey: nil))
        let before = try settings()

        let outcome = await connect().connect()

        XCTAssertEqual(outcome, .failed(.notSaved))
        XCTAssertEqual(try settings(), before)
        XCTAssertEqual(keysChanged, 0)
    }

    func testConnectingAnAccountThatNeedsReconnectingWithAWorkingKeyKeepsIt() async throws {
        try link(isaac)
        try store.update(.settings) { $0.accounts[0].state = .needsReconnect }
        try keys.save(try key("z"), for: isaac.id)
        connectAnswer = .success(ConnectResponse(account: isaac, linkKey: nil))

        let outcome = await connect().connect()

        guard case .connected(let entry) = outcome else { return XCTFail("expected connected, got \(outcome)") }
        XCTAssertEqual(entry.state, .active)
        XCTAssertEqual(try keys.key(for: isaac.id), try key("z"))
        XCTAssertEqual(keysChanged, 1)
    }

    func testConnectingAnAccountThatNeedsReconnectingMakesItWorkAgain() async throws {
        try link(WireAccount(id: isaac.id, login: "rmsy", state: .active))
        try store.update(.settings) { $0.accounts[0].state = .needsReconnect }
        try keys.save(try key("z"), for: isaac.id)

        let outcome = await connect().connect()

        guard case .connected(let entry) = outcome else { return XCTFail("expected connected, got \(outcome)") }
        XCTAssertEqual(entry.state, .active)
        XCTAssertEqual(try keys.key(for: isaac.id), try key("a"))
    }

    // MARK: Reauthorize

    func testReauthorizingWithAWorkingKeyKeepsItAndGetsThisDeviceAToken() async throws {
        let other = UUID()
        try link(isaac, by: other)
        try keys.save(try key("z"), for: isaac.id)

        let outcome = await connect().reauthorize(isaac.id)

        guard case .connected(let entry) = outcome else { return XCTFail("expected connected, got \(outcome)") }
        XCTAssertEqual(entry.connectedBy, other, "still the device that connected it")
        XCTAssertEqual(web.opened.map(\.path), ["/login/oauth/authorize"], "no install step")
        XCTAssertEqual(web.opened.first?.queryValue("login"), "rmsy")
        XCTAssertEqual(worker.refreshed.map(\.0), [isaac.id])
        XCTAssertEqual(worker.refreshed.map(\.1), [try key("z")])
        XCTAssertTrue(worker.connected.isEmpty, "no new key")
        XCTAssertEqual(try keys.key(for: isaac.id), try key("z"))
        XCTAssertEqual(try tokens.accounts(), [isaac.id])
        XCTAssertEqual(keysChanged, 0)
    }

    func testReauthorizingWithoutAKeyGetsOneWithoutCuttingOffOtherDevices() async throws {
        try link(isaac)

        let outcome = await connect().reauthorize(isaac.id)

        guard case .connected = outcome else { return XCTFail("expected connected, got \(outcome)") }
        XCTAssertEqual(worker.connected.count, 1, "connecting again adds a key; the others keep working")
        XCTAssertEqual(worker.connectKeys, [[]], "no key here to keep")
        XCTAssertEqual(try keys.key(for: isaac.id), try key("a"))
        XCTAssertEqual(try tokens.accounts(), [isaac.id])
        XCTAssertEqual(keysChanged, 1)
    }

    func testReauthorizingWithARefusedKeyGetsANewOne() async throws {
        try link(isaac)
        try keys.save(try key("z"), for: isaac.id)
        refreshAnswer = .failure(WorkerError.worker(ErrorBody(code: .badLinkKey), status: 401))

        let outcome = await connect().reauthorize(isaac.id)

        guard case .connected = outcome else { return XCTFail("expected connected, got \(outcome)") }
        XCTAssertEqual(worker.connectKeys, [[]], "the refused key isn't sent")
        XCTAssertEqual(try keys.key(for: isaac.id), try key("a"))
    }

    func testReauthorizingAsAnotherAccountChangesNothing() async throws {
        try link(isaac)
        signedInAs = .success(1)
        let before = try settings()

        let outcome = await connect().reauthorize(isaac.id)

        XCTAssertEqual(outcome, .failed(.otherAccount))
        XCTAssertTrue(worker.connected.isEmpty, "the Worker never links the other account")
        XCTAssertEqual(try settings(), before)
        XCTAssertEqual(try keys.allKeys(), [:])
        XCTAssertEqual(try tokens.accounts(), [])

        try keys.save(try key("z"), for: isaac.id)
        let withKey = await connect().reauthorize(isaac.id)
        XCTAssertEqual(withKey, .failed(.otherAccount))
        XCTAssertTrue(worker.refreshed.isEmpty)
    }

    func testReauthorizingWhenGitHubCannotSayWhoSignedInFails() async throws {
        try link(isaac)
        signedInAs = .failure(URLError(.notConnectedToInternet))

        let outcome = await connect().reauthorize(isaac.id)

        XCTAssertEqual(outcome, .failed(.offline))
        XCTAssertTrue(worker.connected.isEmpty)
    }

    func testReauthorizingAnAccountNoLongerLinkedFails() async throws {
        let outcome = await connect().reauthorize(isaac.id)
        XCTAssertEqual(outcome, .failed(.notLinked))
        XCTAssertTrue(web.opened.isEmpty)
    }

    // MARK: URLs

    func testTheInstallURLCarriesItsState() throws {
        let url = GitHubApp.installURL(state: "abc")
        XCTAssertEqual(url.absoluteString, "https://github.com/apps/\(GitHubApp.slug)/installations/new?state=abc")
    }
}

// MARK: - Fakes

/// The web sheet: records each page opened and finishes as told. `.echo`
/// finishes on the App's callback with the state it was given and a code.
@MainActor
final class FakeWeb: WebSignIn {
    enum Answer {
        case echo
        case url(String)
        case failure(Error)
    }

    var opened: [URL] = []
    var answers: [Answer] = []

    func open(_ url: URL, callbackScheme: String) async throws -> URL {
        XCTAssertEqual(callbackScheme, "shipped")
        opened.append(url)
        let answer = answers.isEmpty ? .echo : answers.removeFirst()
        switch answer {
        case .echo:
            var callback = URLComponents(string: "shipped://oauth-callback")
            callback?.queryItems = [URLQueryItem(name: "code", value: "the-code"),
                                    URLQueryItem(name: "state", value: url.queryValue("state"))]
            return try XCTUnwrap(callback?.url)
        case .url(let string):
            return try XCTUnwrap(URL(string: string))
        case .failure(let error):
            throw error
        }
    }
}

/// What the fake Worker was asked.
final class WorkerCalls: @unchecked Sendable {
    private let lock = NSLock()
    private var connects: [(request: ConnectRequest, keys: [LinkKey])] = []
    private var refreshes: [(GitHubUserID, LinkKey)] = []

    var connected: [ConnectRequest] { lock.withLock { connects.map(\.request) } }
    /// The link keys each connect sent.
    var connectKeys: [[LinkKey]] { lock.withLock { connects.map(\.keys) } }
    var refreshed: [(GitHubUserID, LinkKey)] { lock.withLock { refreshes } }

    func record(connect request: ConnectRequest, keys: [LinkKey]) {
        lock.withLock { connects.append((request, keys)) }
    }
    func record(refresh account: GitHubUserID, _ key: LinkKey) { lock.withLock { refreshes.append((account, key)) } }
}

final class MemoryLinkKeys: LinkKeyStoring, @unchecked Sendable {
    private var keys: [GitHubUserID: LinkKey] = [:]
    func key(for account: GitHubUserID) throws -> LinkKey? { keys[account] }
    func allKeys() throws -> [GitHubUserID: LinkKey] { keys }
    func save(_ key: LinkKey, for account: GitHubUserID) throws { keys[account] = key }
    func delete(for account: GitHubUserID) throws { keys[account] = nil }
}

final class MemoryTokens: GitHubTokenStoring, @unchecked Sendable {
    private var storages: [GitHubUserID: InMemoryTokenStorage] = [:]

    func storage(for account: GitHubUserID) -> TokenStorage {
        if let storage = storages[account] { return storage }
        let storage = InMemoryTokenStorage()
        storages[account] = storage
        return storage
    }

    func accounts() throws -> Set<GitHubUserID> {
        Set(storages.filter { (try? $0.value.getString(account: TokenManager.accessAccount)) != nil }.keys)
    }

    func delete(for account: GitHubUserID) throws { storages[account] = nil }
}

extension URL {
    /// The value of the query item `name`.
    func queryValue(_ name: String) -> String? {
        URLComponents(url: self, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }
}
