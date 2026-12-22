// CountsBranchesPage.swift
import SwiftUI
import SharedKit

/// Branches, from its board: the rule for every repo, and the repos with
/// their own. "Add a repo" picks one, and picking it opens its own page.
/// A rule applies as it is picked; Done only closes the page.
struct CountsBranchesPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var editor = CountsEditor()
    @State private var isPicking = false
    /// A repo picked in the sheet, opened once the sheet has gone: a push
    /// during its dismissal can be dropped.
    @State private var picked: String?
    /// The repo whose own rule is open, as "owner/name".
    @State private var repo: String?

    var body: some View {
        let catalog = model.snapshot.repoCatalog
        let ownRules = CountsList.ownRules(model.settings, catalog: catalog)
        CountsPage(title: CountsText.branchesTitle, titleStyle: .headline, lede: CountsText.branchesLede,
                   marker: "whatCounts.branches", editor: editor) {
            VStack(alignment: .leading, spacing: 0) {
                BranchRuleChoice(selected: editor.shown(model.settings, now: model.now).branchRule.value) { rule in
                    guard rule != model.settings.branchRule.value else { return }
                    editor.request(.branchRule(rule), in: model)
                }
                // With no list yet, there is nothing to add.
                if !ownRules.isEmpty || !catalog.repos.isEmpty {
                    ListSectionHeader(CountsText.ownRules)
                        .padding(.top, Spacing.xl)
                    ShippedList {
                        ForEach(ownRules) { own in
                            Button { repo = own.fullName } label: { OwnRuleRow(own: own) }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("whatCounts.ownRule.\(own.id)")
                        }
                        if !catalog.repos.isEmpty {
                            addButton
                        }
                    }
                }
            }
        } footer: {
            Button { dismiss() } label: { CountsText.done }
                .buttonStyle(.shippedPrimary)
                .accessibilityIdentifier("whatCounts.branches.done")
        }
        .sheet(isPresented: $isPicking, onDismiss: {
            repo = picked
            picked = nil
        }) {
            CountsRepoPicker { fullName in
                picked = fullName
                isPicking = false
            }
        }
        .navigationDestination(item: $repo) { CountsRepoRulePage(fullName: $0) }
    }

    private var addButton: some View {
        Button { isPicking = true } label: {
            CountsText.addRepo
                .shippedFont(.rowLabel)
                .foregroundStyle(.brandText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, Spacing.m)
                .frame(maxWidth: .infinity, minHeight: Size.minimumHitTarget, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("whatCounts.branches.add")
    }
}

/// A repo with its org under it and its own rule beside it, or under both at
/// accessibility text sizes.
private struct OwnRuleRow: View {
    let own: RepoRule

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let name = RepoName(own.fullName)
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.m))
        layout {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(verbatim: name.name)
                    .shippedFont(.rowLabel)
                    .foregroundStyle(.textPrimary)
                Text(verbatim: name.owner)
                    .shippedFont(.footnote)
                    .foregroundStyle(.textSecondary)
            }
            if !dynamicTypeSize.isAccessibilitySize {
                Spacer(minLength: 0)
            }
            CountsText.rule(own.rule)
                .shippedFont(.rowValue)
                .foregroundStyle(.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, Spacing.m)
        .frame(maxWidth: .infinity, minHeight: Size.minimumHitTarget, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
