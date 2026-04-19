import SwiftUI
import SharedKit

struct GoalEditorView: View {
    @EnvironmentObject private var appState: AppState

    @State private var commitsEnabled: Bool = false
    @State private var commits: Int = 1
    @State private var prsEnabled: Bool = false
    @State private var prs: Int = 1
    @State private var issuesEnabled: Bool = false
    @State private var issues: Int = 1
    @State private var combiner: Combiner = .all

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Require", selection: $combiner) {
                        Text("All enabled (AND)").tag(Combiner.all)
                        Text("Any enabled (OR)").tag(Combiner.any)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Combiner")
                } footer: {
                    Text(combiner == .all
                         ? "Unlock when every enabled metric hits its target."
                         : "Unlock when any enabled metric hits its target.")
                }

                metricSection(title: "Commits", enabled: $commitsEnabled, value: $commits)
                metricSection(title: "PRs closed", enabled: $prsEnabled, value: $prs)
                metricSection(title: "Issues closed", enabled: $issuesEnabled, value: $issues)
            }
            .navigationTitle("Goal")
        }
        .onAppear(perform: load)
        .onChange(of: derivedGoal) { newGoal in
            appState.setGoal(newGoal)
        }
    }

    /// The Goal value implied by the current form state. One `.onChange` on
    /// this collapses what would otherwise be seven near-identical listeners.
    private var derivedGoal: Goal {
        Goal(
            commits: commitsEnabled ? commits : nil,
            prsClosed: prsEnabled ? prs : nil,
            issuesClosed: issuesEnabled ? issues : nil,
            combiner: combiner
        )
    }

    @ViewBuilder
    private func metricSection(title: String, enabled: Binding<Bool>, value: Binding<Int>) -> some View {
        Section(title) {
            Toggle("Enabled", isOn: enabled)
            if enabled.wrappedValue {
                Stepper(value: value, in: 1...20) {
                    HStack {
                        Text("Target")
                        Spacer()
                        Text("\(value.wrappedValue)").monospacedDigit()
                    }
                }
            }
        }
    }

    private func load() {
        commitsEnabled = appState.goal.commits != nil
        commits = appState.goal.commits ?? 1
        prsEnabled = appState.goal.prsClosed != nil
        prs = appState.goal.prsClosed ?? 1
        issuesEnabled = appState.goal.issuesClosed != nil
        issues = appState.goal.issuesClosed ?? 1
        combiner = appState.goal.combiner
    }

}
