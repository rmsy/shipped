import SwiftUI
import SharedKit

struct DashboardView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.palette) private var palette
    @Environment(\.theme) private var theme

    @State private var reconcileError: String?
    @State private var isReconciling = false

    // Placeholder data until real GitHub contributions + streak history land
    // (issues #7, #8). Fixed seed, so the grid doesn't re-roll across renders.
    @State private var gridData = CommitGridData.buildYearData()
    private let placeholderStreak = 47

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Text(dateOverline)
                        .font(Tokens.monoFootnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.top, 4)

                    heroCard
                    yearGridCard
                    actionsCard

                    if let err = reconcileError {
                        Text(err)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 20)
                    }
                }
                .padding(.bottom, 24)
            }
            .navigationTitle("Today")
            .refreshable { await reconcile() }
        }
    }

    // MARK: - Hero

    private var commits: Int { appState.progress.commits }
    private var commitsTarget: Int { appState.goal.commits ?? 1 }
    private var met: Bool { GoalEvaluator.isMet(goal: appState.goal, progress: appState.progress) }
    private var progressFraction: Double {
        min(1, Double(commits) / Double(max(commitsTarget, 1)))
    }

    private var heroCard: some View {
        HStack(spacing: 18) {
            ZStack {
                RingProgress(
                    progress: progressFraction,
                    met: met,
                    palette: palette,
                    theme: theme
                )
                VStack(spacing: 4) {
                    Text("\(commits)")
                        .font(Tokens.mono(36, weight: .bold))
                        .foregroundStyle(theme.text)
                    Text("of \(commitsTarget)")
                        .font(Tokens.mono(12))
                        .foregroundStyle(theme.sec)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                statusBadge
                Text(met ? "Goal met — apps unlocked" : "Keep shipping")
                    .font(.headline)
                    .foregroundStyle(theme.text)
                Text(subtitleText)
                    .font(Tokens.mono(13))
                    .foregroundStyle(theme.sec)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18)
        .background(theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 20)
    }

    private var statusBadge: some View {
        let color: Color = met ? palette.accent : theme.ter
        let label = met ? "UNLOCKED" : "SHIELDED"
        return HStack(spacing: 6) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(met ? palette.accentDeep : theme.sec)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(met ? palette.scale[1] : Color.clear, in: Capsule())
        .overlay(Capsule().stroke(met ? Color.clear : theme.sep, lineWidth: 1))
    }

    private static let unlockTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private var subtitleText: String {
        if met {
            if let at = appState.progress.unlockedAt {
                return "since \(Self.unlockTimeFormatter.string(from: at))"
            }
            return "since unlock"
        }
        return "\(max(0, commitsTarget - commits)) to go"
    }

    // MARK: - Year grid

    private var yearGridCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Last 12 months")
                Spacer()
                Text("\(placeholderStreak)d streak")
            }
            .font(Tokens.mono(12))
            .foregroundStyle(theme.sec)

            CommitGrid(
                data: gridData,
                palette: palette,
                theme: theme,
                highlight: (52, 4)
            )
            HStack {
                Spacer()
                CommitGridLegend(palette: palette, theme: theme)
            }
        }
        .padding(14)
        .background(theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 20)
    }

    // MARK: - Actions

    private var actionsCard: some View {
        VStack(spacing: 12) {
            Button {
                Task { await reconcile() }
            } label: {
                Label(isReconciling ? "Checking…" : "Re-check now",
                      systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isReconciling)
            .padding(.horizontal, 20)
        }
    }

    // MARK: - Helpers

    private static let overlineFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE · MMM d"
        return f
    }()

    private var dateOverline: String {
        Self.overlineFormatter.string(from: Date()).uppercased()
    }

    @MainActor
    private func reconcile() async {
        isReconciling = true
        defer { isReconciling = false }
        reconcileError = nil
        do {
            let tokenManager = appState.tokenManager
            let client = GitHubClient(
                tokenProvider: { try await tokenManager.currentAccessToken() },
                onUnauthorized: { try await tokenManager.forceRefresh() }
            )
            _ = try await Reconciler.reconcile(
                client: client,
                storage: appState.storage,
                shieldSyncer: ShieldController()
            )
            appState.refreshFromStorage()
        } catch {
            reconcileError = String(describing: error)
        }
    }
}
