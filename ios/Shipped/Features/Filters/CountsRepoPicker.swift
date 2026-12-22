// CountsRepoPicker.swift
import SwiftUI
import SharedKit

/// Pick a repo, from its board: every listed repo under its org, with its
/// own rule beside it if it has one, and a search field.
struct CountsRepoPicker: View {
    /// The repo picked, as "owner/name".
    let pick: (String) -> Void

    @Environment(AppModel.self) private var model

    var body: some View {
        // Typing re-runs only the list's own body, which filters these.
        SearchableRepos(owners: CountsList.owners(model.settings, catalog: model.snapshot.repoCatalog),
                        rules: model.settings.repoBranchRules, pick: pick)
            .background(.canvas)
            .presentationDetents([.fraction(0.75), .large])
            .testMarker("whatCounts.pick")
    }
}

private struct SearchableRepos: View {
    let owners: [CountsOwner]
    let rules: [String: Stamped<BranchRule?>]
    let pick: (String) -> Void

    @State private var search = ""

    var body: some View {
        let matching = CountsList.matching(search, in: owners)
        ScrollView {
            // Not lazy, for the accessibility audit: see `CountsOwnerPage`.
            VStack(alignment: .leading, spacing: 0) {
                CountsText.pickRepo
                    .shippedFont(.title)
                    .foregroundStyle(.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                SearchField(text: $search)
                    .padding(.top, Spacing.m)
                if matching.isEmpty {
                    CountsText.noMatch
                        .shippedFont(.lede)
                        .foregroundStyle(.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Spacing.card)
                        .accessibilityIdentifier("whatCounts.pick.noMatch")
                }
                ForEach(matching) { owner in
                    ListSectionHeader(Text(verbatim: owner.login))
                        .padding(.top, Spacing.card)
                    ForEach(owner.repos) { repo in
                        if repo.id != owner.repos.first?.id { Hairline() }
                        Button { pick(repo.fullName) } label: {
                            ValueRow(Text(verbatim: repo.name), value: rule(of: repo))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("whatCounts.pick.\(repo.id)")
                    }
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.xl)
        }
        .scrollDismissesKeyboard(.immediately)
    }

    private func rule(of repo: CountsOwner.Repo) -> Text? {
        guard let own = rules[repo.id]?.value else { return nil }
        return CountsText.rule(own)
    }
}

private struct SearchField: View {
    @Binding var text: String

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: "magnifyingglass")
                .shippedFont(.button)
                .foregroundStyle(.textSecondary)
                .accessibilityHidden(true)
            TextField(text: $text, prompt: CountsText.search.foregroundStyle(Color.textSecondary)) {
                CountsText.search
            }
            .shippedFont(.eyebrow)
            .foregroundStyle(.textPrimary)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .submitLabel(.search)
            .frame(minHeight: Size.minimumHitTarget)
            .accessibilityIdentifier("whatCounts.pick.search")
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .shippedFont(.button)
                        .foregroundStyle(.textSecondary)
                        .frame(minWidth: Size.minimumHitTarget, minHeight: Size.minimumHitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(CountsText.clearSearch)
                .accessibilityIdentifier("whatCounts.pick.clear")
            }
        }
        .padding(.leading, Spacing.m)
        .padding(.trailing, text.isEmpty ? Spacing.m : 0)
        // Room above and below once large text outgrows the minimum height.
        .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? Spacing.m : 0)
        // The board's 12-point corners, to the nearest radius there is.
        .background(.surface, in: RoundedRectangle(cornerRadius: Radius.historyCell, style: .continuous))
    }
}
