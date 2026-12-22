// CountsRepoRulePage.swift
import SwiftUI
import SharedKit

/// One repo's own branch rule, from its board. A repo just picked has none
/// until the user chooses, so neither rule is marked. "Use the same rule as
/// other repos" takes its own rule away and closes the page.
struct CountsRepoRulePage: View {
    /// "owner/name", as the list spells it.
    let fullName: String

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var editor = CountsEditor()

    var body: some View {
        let name = RepoName(fullName)
        CountsPage(eyebrow: CountsText.branches, title: Text(verbatim: name.name), titleStyle: .headline,
                   lede: CountsText.inOwner(name.owner), marker: "whatCounts.repoRule", editor: editor) {
            BranchRuleChoice(selected: ownRule(in: editor.shown(model.settings, now: model.now))) { rule in
                guard rule != ownRule(in: model.settings) else { return }
                editor.request(.repoRule(fullName, rule), in: model)
            }
        } footer: {
            VStack(spacing: Spacing.s) {
                if ownRule(in: model.settings) != nil {
                    Button {
                        editor.request(.repoRule(fullName, nil), in: model) { dismiss() }
                    } label: {
                        CountsText.sameRule
                    }
                    .buttonStyle(.shippedSecondary)
                    .accessibilityIdentifier("whatCounts.repoRule.same")
                }
                Button { dismiss() } label: { CountsText.done }
                    .buttonStyle(.shippedPrimary)
                    .accessibilityIdentifier("whatCounts.repoRule.done")
            }
        }
    }

    private func ownRule(in settings: UserSettings) -> BranchRule? {
        settings.repoBranchRules[fullName.lowercased()]?.value
    }
}
