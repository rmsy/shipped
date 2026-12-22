// ConnectGitHubStep.swift
import SwiftUI
import SharedKit

/// Step 5, Connect GitHub: one button runs the connect step (#102). Linked,
/// the step finishes and the last 28 days start loading for the next one.
/// Cancelled, it stays as it was; anything else says why in place of the
/// line under the dots, and the same button tries again.
struct ConnectGitHubStep: View {
    @Environment(AppModel.self) private var model
    @Environment(\.onboarding) private var onboarding
    @Environment(\.onboardingSurface) private var surface
    @Environment(\.gitHubAccounts) private var ownAccounts
    @Environment(\.goalHistory) private var ownHistory

    @State private var connecting = false
    /// Why the last try didn't work, in words.
    @State private var failure: String?

    init(failure: String? = nil) {
        _failure = State(initialValue: failure)
    }

    var body: some View {
        SetupPage(
            title: Text("Connect GitHub.", tableName: "OnboardingGoal", comment: "Connect GitHub step's headline."),
            shape: .symbol(.commit),
            artLabel: Text("Commit", tableName: "OnboardingGoal",
                           comment: "Connect GitHub step: VoiceOver's name for the picture of a commit (a ring on a line) in dots."),
            info: info
        ) {
            Button { connect() } label: { ConnectLabel() }
                .buttonStyle(surface.buttonStyle)
                .disabled(connecting)
                .accessibilityIdentifier("onboarding.continue")
        }
    }

    private var info: Text {
        if let failure { return Text(verbatim: failure) }
        return Text("See your commits from the last \(Baseline.length) days.", tableName: "OnboardingGoal",
                    comment: "Connect GitHub step: the line under the dots, as 'See your commits from the last 28 days.'")
    }

    private func connect() {
        guard !connecting else { return }
        connecting = true
        Task {
            let outcome = await (ownAccounts ?? model.gitHubAccounts).connect()
            connecting = false
            show(ConnectFailureText.message(for: outcome))
            switch outcome {
            case .connected, .alreadyLinked:
                (ownHistory ?? model.goalHistory).read(again: true)
                onboarding.finish()
            case .cancelled, .appNotInstalled, .failed:
                break
            }
        }
    }

    private func show(_ message: String?) {
        withShippedAnimation(Motion.fade) { failure = message }
        if let message { AccessibilityNotification.Announcement(message).post() }
    }
}

/// The button's words, with GitHub's mark beside them as on the board. The
/// words need the line to themselves at accessibility sizes.
private struct ConnectLabel: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var markSize: CGFloat = 22

    var body: some View {
        HStack(spacing: Spacing.s) {
            Text("Connect GitHub", tableName: "OnboardingGoal",
                 comment: "Connect GitHub step: the button that connects a GitHub account.")
            if !dynamicTypeSize.isAccessibilitySize {
                GitHubMark()
                    .frame(width: markSize, height: markSize)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// GitHub's mark, from the board.
struct GitHubMark: Shape {
    /// In a 24-point box.
    static let pathData = """
        M12 .7a11.6 11.6 0 0 0-3.7 22.6c.6.1.8-.3.8-.6v-2.2c-3.2.7-3.9-1.4-3.9-1.4-.5-1.4-1.3-1.7-1.3-1.7\
        -1.1-.7.1-.7.1-.7 1.2.1 1.8 1.2 1.8 1.2 1 1.8 2.7 1.3 3.4 1 .1-.7.4-1.2.7-1.5-2.6-.3-5.3-1.3-5.3-5.8 \
        0-1.3.5-2.3 1.2-3.1-.1-.3-.5-1.5.1-3.1 0 0 1-.3 3.2 1.2a11.4 11.4 0 0 1 5.8 0c2.2-1.5 3.2-1.2 3.2-1.2\
        .6 1.6.2 2.8.1 3.1.8.8 1.2 1.8 1.2 3.1 0 4.5-2.7 5.5-5.3 5.8.4.4.8 1.1.8 2.2v3.1c0 .3.2.7.8.6\
        A11.6 11.6 0 0 0 12 .7Z
        """
    private static let polygons = (try? DotPath.polygons(pathData)) ?? []

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 24
        var path = Path()
        for polygon in Self.polygons {
            path.addLines(polygon.map { CGPoint(x: $0.x, y: $0.y) })
            path.closeSubpath()
        }
        return path.applying(CGAffineTransform(translationX: rect.midX - 12 * scale, y: rect.midY - 12 * scale)
            .scaledBy(x: scale, y: scale))
    }
}

#if DEBUG
#Preview("Connect GitHub") {
    OnboardingStepHost(.connectGitHub).onFixture(.notSetUp, inNavigationStack: false)
}
#Preview("Connect GitHub, failed") {
    OnboardingStepHost(.connectGitHub) { ConnectGitHubStep(failure: ConnectFailureText.failed(.offline, login: nil)) }
        .onFixture(.notSetUp, inNavigationStack: false)
}
#endif
