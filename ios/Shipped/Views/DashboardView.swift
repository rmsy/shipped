// DashboardView.swift
import SwiftUI
import SharedKit

struct DashboardView: View {
    @EnvironmentObject private var appState: AppState
    @State private var reconcileError: String?
    @State private var isReconciling = false

    var body: some View {
        NavigationStack {
            List {
                Section("Today") {
                    if let target = appState.goal.commits {
                        ProgressRow(label: "Commits",
                                    value: appState.progress.commits,
                                    target: target)
                    }
                    if let target = appState.goal.prsClosed {
                        ProgressRow(label: "PRs closed",
                                    value: appState.progress.prsClosed,
                                    target: target)
                    }
                    if let target = appState.goal.issuesClosed {
                        ProgressRow(label: "Issues closed",
                                    value: appState.progress.issuesClosed,
                                    target: target)
                    }
                }

                Section {
                    HStack {
                        Label(statusText,
                              systemImage: goalMet ? "checkmark.seal.fill" : "hourglass")
                        Spacer()
                        if let unlockedAt = appState.progress.unlockedAt {
                            Text(unlockedAt, style: .time)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section {
                    Button {
                        Task { await reconcile() }
                    } label: {
                        if isReconciling {
                            ProgressView()
                        } else {
                            Label("Re-check now", systemImage: "arrow.clockwise")
                        }
                    }
                    .disabled(isReconciling)
                    if let err = reconcileError {
                        Text(err).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Today")
            .refreshable { await reconcile() }
        }
    }

    private var goalMet: Bool {
        GoalEvaluator.isMet(goal: appState.goal, progress: appState.progress)
    }

    private var statusText: String {
        goalMet ? "Goal met — apps unlocked" : "Keep shipping"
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

private struct ProgressRow: View {
    let label: String
    let value: Int
    let target: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                Spacer()
                Text("\(value) / \(target)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            ProgressView(value: min(Double(value), Double(target)),
                         total: Double(max(target, 1)))
        }
    }
}
