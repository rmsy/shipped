// CountsRepoPicker.swift
import SwiftUI
import SharedKit

/// Pick a repo, from its board: every listed repo under its org, with its
/// own rule beside it if it has one, and a search field.
struct CountsRepoPicker: View {
    /// The repo picked, as "owner/name".
    let pick: (String) -> Void

    @Environment(AppModel.self) private var model
    @State private var search = ""

    var body: some View {
        let catalog = model.snapshot.repoCatalog
        let owners = CountsList.matching(search, in: CountsList.owners(model.settings, catalog: catalog))
        let rules = Dictionary(CountsList.ownRules(model.settings, catalog: catalog).map { ($0.id, $0.rule) },
                               uniquingKeysWith: { first, _ in first })
        ScrollView {
            // Lazy: the list can hold hundreds of repos.
            LazyVStack(alignment: .leading, spacing: 0) {
                CountsText.pickRepo
                    .shippedFont(.title)
                    .foregroundStyle(.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                SearchField(text: $search)
                    .padding(.top, Spacing.m)
                if owners.isEmpty {
                    CountsText.noMatch
                        .shippedFont(.lede)
                        .foregroundStyle(.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Spacing.card)
                        .accessibilityIdentifier("whatCounts.pick.noMatch")
                }
                ForEach(owners) { owner in
                    ListSectionHeader(Text(verbatim: owner.login))
                        .padding(.top, Spacing.card)
                    ForEach(owner.repos) { repo in
                        if repo.id != owner.repos.first?.id { Hairline() }
                        Button { pick(repo.fullName) } label: {
                            ValueRow(Text(verbatim: repo.name), value: rules[repo.id].map(CountsText.rule))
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
        .background(.canvas)
        .presentationDetents([.fraction(0.75), .large])
        .testMarker("whatCounts.pick")
    }
}

private struct SearchField: View {
    @Binding var text: String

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
        // The board's 12-point corners, to the nearest radius there is.
        .background(.surface, in: RoundedRectangle(cornerRadius: Radius.historyCell, style: .continuous))
    }
}
