// SignInView.swift
import SwiftUI
import AuthenticationServices
import SharedKit

struct SignInView: View {
    @EnvironmentObject private var appState: AppState
    @State private var errorMessage: String?
    @State private var isLoading = false

    private let redirectScheme = "shipped"
    private let redirectURL = "shipped://oauth-callback"

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Text("Shipped")
                .font(.largeTitle.bold())
            Text("Earn your apps by shipping real GitHub work.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 32)
            Spacer()
            Button {
                Task { await signIn() }
            } label: {
                Label("Sign in with GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.black)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .disabled(isLoading)
            if let msg = errorMessage {
                Text(msg).font(.footnote).foregroundStyle(.red)
            }
        }
        .padding()
    }

    @MainActor
    private func signIn() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let verifier = PKCE.generateVerifier()
            let challenge = PKCE.challenge(for: verifier)
            let state = PKCE.randomState()

            let code = try await performOAuth(challenge: challenge, state: state)
            let tokenManager = appState.tokenManager
            _ = try await tokenManager.exchangeCode(
                code: code,
                codeVerifier: verifier,
                redirectURI: redirectURL
            )

            let client = GitHubClient(
                tokenProvider: { try await tokenManager.currentAccessToken() },
                onUnauthorized: { try await tokenManager.forceRefresh() }
            )
            let user = try await client.fetchUser()
            appState.storage.userLogin = user.login

            // Populate installation ids so the Worker knows which webhooks
            // should fan out to this device, then register for silent pushes.
            let installationIds = (try? await client.fetchInstallationIds()) ?? []
            appState.storage.installationIds = installationIds
            if let apnsToken = appState.storage.apnsToken, !installationIds.isEmpty {
                let ghToken = try? await tokenManager.currentAccessToken()
                try? await BackendClient().registerDevice(
                    apnsToken: apnsToken,
                    installationIds: installationIds,
                    githubToken: ghToken
                )
            }

            appState.refreshFromStorage()
        } catch {
            errorMessage = String(describing: error)
        }
    }

    private func performOAuth(challenge: String, state: String) async throws -> String {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "github.com"
        components.path = "/login/oauth/authorize"
        components.queryItems = [
            URLQueryItem(name: "client_id", value: AppState.githubClientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: redirectURL),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
        ]
        guard let authURL = components.url else {
            throw SignInError.invalidAuthorizeURL
        }
        // Debug: log the exact URL passed to ASWebAuthenticationSession so we
        // can verify every PKCE parameter made the hop to GitHub.
        print("[SignIn] authorize URL: \(authURL.absoluteString)")

        return try await withCheckedThrowingContinuation { cont in
            let session = ASWebAuthenticationSession(
                url: authURL,
                callbackURLScheme: redirectScheme
            ) { callback, err in
                if let err { cont.resume(throwing: err); return }
                guard
                    let callback,
                    let components = URLComponents(url: callback, resolvingAgainstBaseURL: false),
                    let items = components.queryItems,
                    let returnedState = items.first(where: { $0.name == "state" })?.value,
                    let code = items.first(where: { $0.name == "code" })?.value
                else {
                    cont.resume(throwing: SignInError.missingCallbackParameters)
                    return
                }
                guard returnedState == state else {
                    cont.resume(throwing: SignInError.stateMismatch)
                    return
                }
                cont.resume(returning: code)
            }
            session.presentationContextProvider = AuthPresenter.shared
            // Share cookies with Safari so the user sees the iOS consent sheet
            // ("Shipped would like to use 'github.com' to sign in") and reuses
            // any existing github.com login on subsequent sign-ins.
            session.prefersEphemeralWebBrowserSession = false
            if !session.start() {
                cont.resume(throwing: SignInError.couldNotStartSession)
            }
        }
    }
}

enum SignInError: Error {
    case invalidAuthorizeURL
    case missingCallbackParameters
    case stateMismatch
    case couldNotStartSession
}

private final class AuthPresenter: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = AuthPresenter()
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }
}
