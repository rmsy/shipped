// ProblemScreen.swift
import SwiftUI
import SharedKit
import UIKit

/// When Shipped can't do its job: what is wrong, and the one action that
/// fixes it, from the boards OffReconnect, OffNoApp and OffScreenTime. The
/// shell shows it in place of the tabs while `AppModel.problem` names one,
/// and it goes by itself once the cause does; a fix that works also goes
/// back to Today.
///
/// - Reconnect GitHub: signs in again as the account (#102's reauthorize).
///   If GitHub then says the App is installed nowhere, the page turns into
///   Connect GitHub, which installs it.
/// - GitHub isn't connected: #102's connect step.
/// - Screen Time access is off: Apple's prompt again; declined, it also
///   offers iOS Settings. Coming back with access on clears it
///   (`ScreenTimeAccessCheck`).
struct ProblemScreen: View {
    let problem: Problem

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.openURL) private var openURL

    @State private var working = false
    @State private var appMissing = false
    @State private var failure: ConnectFailure?
    @State private var screenTimeDeclined = false

    var body: some View {
        let page = ProblemPage(problem, appMissing: appMissing)
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Spacer(minLength: Spacing.xl)
                    title(page)
                        .shippedFont(.headline)
                        .foregroundStyle(.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    message(page)
                        .shippedFont(.lede)
                        .foregroundStyle(.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Spacing.m)
                    if let failure {
                        Text(verbatim: failureText(failure))
                            .shippedFont(.lede)
                            .foregroundStyle(.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, Spacing.m)
                            .accessibilityIdentifier("problem.failure")
                    }
                    buttons(page)
                        .padding(.top, Spacing.xxl)
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .bottomLeading)
                .testMarker("problem.\(problem.rawValue)")
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(.canvas)
        .setupPrompts(model.setupSystem)
        .onChange(of: failure) { _, failure in
            guard let failure else { return }
            AccessibilityNotification.Announcement(failureText(failure)).post()
        }
    }

    // MARK: Buttons

    @ViewBuilder private func buttons(_ page: ProblemPage) -> some View {
        VStack(spacing: Spacing.s) {
            Button { act(page) } label: { buttonTitle(page) }
                .buttonStyle(.shippedPrimary)
                .disabled(working)
                .accessibilityIdentifier("problem.fix")
            if page == .screenTimeOff, screenTimeDeclined {
                Button { openSettings() } label: {
                    Text("Open Settings", tableName: "Problems",
                         comment: "Screen Time access is off, after Apple's prompt was declined: opens iOS Settings.")
                }
                .buttonStyle(.shippedSecondary)
                .accessibilityIdentifier("problem.openSettings")
            }
        }
    }

    private func act(_ page: ProblemPage) {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            switch page {
            case .reconnectGitHub: await reconnect()
            case .connectGitHub: await connect()
            case .screenTimeOff: await turnScreenTimeOn()
            }
        }
    }

    /// Reconnects the first account that needs it. With several, the rest
    /// show in Settings › GitHub accounts once one works again.
    private func reconnect() async {
        guard let account = model.accounts.first(where: { $0.state == .needsReconnect }) else { return }
        let outcome = await model.problemFixes.reconnect(account.id)
        handle(ConnectResult(outcome, reconnecting: true))
    }

    private func connect() async {
        let outcome = await model.problemFixes.connect()
        handle(ConnectResult(outcome, reconnecting: false))
    }

    private func handle(_ result: ConnectResult) {
        switch result {
        case .fixed:
            failure = nil
            router.tab = .today
        case .unchanged:
            break
        case .appMissing:
            failure = nil
            withShippedAnimation(Motion.fade) { appMissing = true }
        case .failed(let reason):
            failure = reason
        }
    }

    private func turnScreenTimeOn() async {
        let system = model.setupSystem
        guard await system.requestScreenTime() else {
            withShippedAnimation(Motion.fade) { screenTimeDeclined = true }
            return
        }
        // If it can't be saved, the screen stays, and tapping again (which
        // no longer prompts) saves it.
        guard (try? model.updateDevice { $0.screenTimeAllowed = true }) != nil else { return }
        router.tab = .today
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }

    // MARK: Copy

    private func title(_ page: ProblemPage) -> Text {
        switch page {
        case .reconnectGitHub:
            return Text("Reconnect GitHub.", tableName: "Problems",
                        comment: "Reconnect GitHub screen: the headline, when no linked account works.")
        case .connectGitHub:
            return Text("GitHub isn’t connected.", tableName: "Problems",
                        comment: "GitHub isn't connected screen: the headline, when no account is linked or the App is installed nowhere.")
        case .screenTimeOff:
            return Text("Screen Time access is off.", tableName: "Problems",
                        comment: "Screen Time access is off screen: the headline.")
        }
    }

    private func message(_ page: ProblemPage) -> Text {
        switch page {
        case .reconnectGitHub:
            return Text("Shipped can’t see your commits right now, so your apps stay locked until you reconnect GitHub.",
                        tableName: "Problems", comment: "Reconnect GitHub screen: the line under the headline.")
        case .connectGitHub:
            return Text("Shipped needs access to your repos to see your commits. You choose which repos.",
                        tableName: "Problems", comment: "GitHub isn't connected screen: the line under the headline.")
        case .screenTimeOff:
            return Text("Shipped can’t lock your apps without it. Your streak and history are safe.",
                        tableName: "Problems", comment: "Screen Time access is off screen: the line under the headline.")
        }
    }

    private func buttonTitle(_ page: ProblemPage) -> Text {
        switch page {
        case .reconnectGitHub:
            return Text("Reconnect GitHub", tableName: "Problems",
                        comment: "Reconnect GitHub screen: the button that signs in to GitHub again.")
        case .connectGitHub:
            return Text("Connect GitHub", tableName: "Problems",
                        comment: "GitHub isn't connected screen: the button that connects a GitHub account.")
        case .screenTimeOff:
            return Text("Turn it back on", tableName: "Problems",
                        comment: "Screen Time access is off screen: the button that asks for Screen Time access again.")
        }
    }

    private func failureText(_ failure: ConnectFailure) -> String {
        switch failure {
        case .offline:
            return String(localized: "No connection. Try again.", table: "Problems",
                          comment: "Connecting GitHub failed: no internet connection.")
        case .signIn:
            return String(localized: "GitHub didn’t sign you in. Try again.", table: "Problems",
                          comment: "Connecting GitHub failed: GitHub refused the sign-in, or it came back wrong.")
        case .otherAccount:
            let login = model.accounts.first { $0.state == .needsReconnect }?.login ?? ""
            return String(localized: "That’s another GitHub account. Sign in as \(login).", table: "Problems",
                          comment: "Reconnecting GitHub failed: the user signed in as another account. The placeholder is the GitHub username to sign in as.")
        case .tryLater:
            return String(localized: "Too many tries. Try again in a few minutes.", table: "Problems",
                          comment: "Connecting GitHub failed: too many tries.")
        case .noRepos:
            return String(localized: "Choose at least one repo for Shipped.", table: "Problems",
                          comment: "Connecting GitHub failed: the GitHub App was installed with no repos.")
        case .other:
            return String(localized: "That didn’t work. Try again.", table: "Problems",
                          comment: "Connecting GitHub failed for any other reason.")
        }
    }
}

#if DEBUG
#Preview("Reconnect") { ProblemScreen(problem: .reconnectGitHub).onFixture(.reconnectGitHub, inNavigationStack: false) }
#Preview("Not connected") {
    ProblemScreen(problem: .gitHubNotConnected).onFixture(.gitHubNotConnected, inNavigationStack: false)
}
#Preview("Screen Time") { ProblemScreen(problem: .screenTimeOff).onFixture(.screenTimeOff, inNavigationStack: false) }
#endif
