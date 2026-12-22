// CountsReposPage.swift
import SwiftUI
import SharedKit

/// Repos, from its boards: the orgs and accounts in the synced list, each
/// with how many of its repos count, and when the list was last updated. A
/// device that can update the list links to GitHub to choose what Shipped
/// can see; one that can't offers "Reauthorize GitHub". With every repo off,
/// a note says nothing counts.
struct CountsReposPage: View {
    let list: RepoListUpdate

    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @State private var editor = CountsEditor()
    /// The org or account whose page is open.
    @State private var owner: String?

    var body: some View {
        let catalog = model.snapshot.repoCatalog
        let repos = SettingsSummary.repos(model.settings, catalog: catalog)
        CountsPage(title: CountsText.repos, lede: repos.map(CountsText.reposLede), marker: "whatCounts.repos",
                   editor: editor) {
            VStack(alignment: .leading, spacing: 0) {
                ShippedList {
                    ForEach(CountsList.owners(model.settings, catalog: catalog)) { owner in
                        Button {
                            self.owner = owner.login
                        } label: {
                            DetailRow(Text(verbatim: owner.login), detail: CountsText.ownerRow(owner))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("whatCounts.owner.\(owner.id)")
                    }
                }
                if CountsList.nothingCounts(model.settings, catalog: catalog) {
                    MessageCard(CountsText.nothingCountsTitle, message: CountsText.nothingCountsMessage)
                        .padding(.top, Spacing.card)
                        .accessibilityIdentifier("whatCounts.nothingCounts")
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                if let updatedAt = catalog.updatedAt {
                    CountsText.updated(updatedAt, now: model.now, timeZone: model.timeZone, locale: locale)
                        .shippedFont(.message)
                        .foregroundStyle(.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("whatCounts.repos.updated")
                }
                if let failure = list.failure {
                    CountsNotice(AccountsText.notice(failure))
                        .accessibilityIdentifier("whatCounts.repos.failure")
                }
                if list.isWorking {
                    ProgressView()
                        .frame(minWidth: Size.minimumHitTarget, minHeight: Size.minimumHitTarget)
                } else if list.needsToken.isEmpty {
                    link(CountsText.chooseRepos, id: "choose") { await list.chooseRepos() }
                } else {
                    link(CountsText.reauthorize, id: "reauthorize") { await list.reauthorize(model.accounts) }
                }
            }
        }
        .navigationDestination(item: $owner) { CountsOwnerPage(login: $0) }
    }

    private func link(_ title: Text, id: String, action: @escaping @MainActor () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            title
                .underline()
                .shippedFont(.detail)
                .foregroundStyle(.textPrimary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: Size.minimumHitTarget, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("whatCounts.repos.\(id)")
    }
}
