// WhatCountsScreen.swift
import SwiftUI
import SharedKit

/// What counts, from its board, opened from Settings: today's progress, how
/// many repos count, the branch rule, and co-authored commits under
/// Advanced. Its own pages are pushed inside this feature. Every change
/// saves at once (`CountsEditor`), and nothing here is sent to the server.
struct WhatCountsScreen: View {
    private enum Page: Hashable {
        case repos, branches
    }

    @Environment(AppModel.self) private var model
    @State private var editor = CountsEditor()
    @State private var list = RepoListUpdate()
    @State private var page: Page?

    var body: some View {
        let settings = model.settings
        CountsPage(title: CountsText.title, lede: CountsText.today(today), marker: "whatCounts", editor: editor) {
            VStack(alignment: .leading, spacing: 0) {
                ShippedList {
                    row(CountsText.repos,
                        detail: SettingsSummary.repos(settings, catalog: model.snapshot.repoCatalog)
                            .map(CountsText.reposRow),
                        to: .repos, id: "repos")
                    row(CountsText.branches,
                        detail: CountsText.branchesRow(
                            settings.branchRule.value,
                            ownRules: CountsList.ownRules(settings, catalog: model.snapshot.repoCatalog).count
                        ),
                        to: .branches, id: "branches")
                }
                ListSectionHeader(CountsText.advanced)
                    .padding(.top, Spacing.xl)
                ToggleRow(CountsText.coAuthored, isOn: Binding(
                    get: { editor.shown(settings, now: model.now).coAuthored.value },
                    set: { editor.request(.coAuthored($0), in: model) }
                ))
                .accessibilityIdentifier("whatCounts.coAuthored")
                CountsText.coAuthoredHelp
                    .shippedFont(.message)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .navigationDestination(item: $page) { page in
            switch page {
            case .repos: CountsReposPage(list: list)
            case .branches: CountsBranchesPage()
            }
        }
        // Not `task`, which would stop the read when a page is pushed.
        .onAppear { Task { await list.open(model.repoListService) } }
    }

    private var today: (counted: Int, goal: Int)? {
        guard model.todayKind == .counting else { return nil }
        return model.todayCount.map { ($0, model.goal) }
    }

    private func row(_ title: Text, detail: Text?, to page: Page, id: String) -> some View {
        Button {
            self.page = page
        } label: {
            DetailRow(title, detail: detail)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("whatCounts.row.\(id)")
    }
}

#if DEBUG
#Preview("Two repos off") { WhatCountsScreen().onFixture(.twoAccounts) }
#Preview("Goal met") { WhatCountsScreen().onFixture(.whatCountsMet) }
#endif
