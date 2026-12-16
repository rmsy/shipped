// TodayDebugControls.swift
// Debug builds only, and only on a fixture's data: the Today board's
// "Simulate commit" and "Reset", for trying the fill and the goal-met
// moment. Not localised, as debug-only text.
#if DEBUG
import SwiftUI
import SharedKit

struct TodayDebugControls: View {
    @Environment(AppModel.self) private var model
    /// The data before the first simulated commit, for Reset.
    @State private var original: AppSnapshot?

    var body: some View {
        if let store = model.source as? FakeStore {
            HStack(spacing: Spacing.s) {
                Button { simulateCommit(in: store) } label: { Text(verbatim: "Simulate commit") }
                // Shown only when there is something to reset: a disabled
                // button fails the accessibility audit's contrast check.
                if original != nil {
                    Button { reset(store) } label: { Text(verbatim: "Reset") }
                }
            }
            .buttonStyle(.shippedSecondary)
            .padding(.horizontal, Spacing.screen)
            .padding(.bottom, Spacing.m)
        }
    }

    /// Adds a commit to today's record, as a push would.
    private func simulateCommit(in store: FakeStore) {
        guard let day = model.todayInterval?.day else { return }
        var snapshot = store.snapshot
        if !snapshot.days.contains(where: { $0.day == day }) {
            snapshot.days.append(DayRecord(day: day))
        }
        guard let index = snapshot.days.lastIndex(where: { $0.day == day }) else { return }
        let number = snapshot.days[index].commits.count + 1
        guard let id = CommitID(rawValue: String(format: "deb0%08lx", number)),
              let account = snapshot.activeAccounts.first?.id else { return }
        snapshot.days[index].commits.append(CommitRecord(
            id: id, repo: "mona/hello-world", branch: "main", defaultBranch: "main",
            accounts: [account], receivedAt: store.now, landedAt: store.now,
            messageLine: "Simulated commit \(number)"
        ))
        if original == nil { original = store.snapshot }
        store.replace(snapshot)
    }

    private func reset(_ store: FakeStore) {
        guard let original else { return }
        store.replace(original)
        self.original = nil
    }
}
#endif
