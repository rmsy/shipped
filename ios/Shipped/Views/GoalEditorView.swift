// GoalEditorView.swift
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
                Section("Combiner") {
                    Picker("Require", selection: $combiner) {
                        Text("All enabled (AND)").tag(Combiner.all)
                        Text("Any enabled (OR)").tag(Combiner.any)
                    }
                    .pickerStyle(.segmented)
                }
                goalSection(title: "Commits", enabled: $commitsEnabled, value: $commits)
                goalSection(title: "PRs closed", enabled: $prsEnabled, value: $prs)
                goalSection(title: "Issues closed", enabled: $issuesEnabled, value: $issues)
            }
            .navigationTitle("Goal")
            .onAppear(perform: load)
            .onChange(of: commitsEnabled) { _, _ in persist() }
            .onChange(of: commits) { _, _ in persist() }
            .onChange(of: prsEnabled) { _, _ in persist() }
            .onChange(of: prs) { _, _ in persist() }
            .onChange(of: issuesEnabled) { _, _ in persist() }
            .onChange(of: issues) { _, _ in persist() }
            .onChange(of: combiner) { _, _ in persist() }
        }
    }

    @ViewBuilder
    private func goalSection(title: String, enabled: Binding<Bool>, value: Binding<Int>) -> some View {
        Section(title) {
            Toggle("Enabled", isOn: enabled)
            if enabled.wrappedValue {
                Stepper("\(title): \(value.wrappedValue)", value: value, in: 1...20)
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

    private func persist() {
        let goal = Goal(
            commits: commitsEnabled ? commits : nil,
            prsClosed: prsEnabled ? prs : nil,
            issuesClosed: issuesEnabled ? issues : nil,
            combiner: combiner
        )
        appState.setGoal(goal)
    }
}
