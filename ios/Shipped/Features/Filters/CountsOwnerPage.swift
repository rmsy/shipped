// CountsOwnerPage.swift
import SwiftUI
import SharedKit

/// One org or account, from its board: a switch for all of it, which repos
/// added later follow, then a switch for each repo with what it got today.
struct CountsOwnerPage: View {
    let login: String

    @Environment(AppModel.self) private var model
    @State private var editor = CountsEditor()

    var body: some View {
        let owner = self.owner
        let today = CountsList.shippedToday(model.today, settings: model.settings, timeZone: model.timeZone)
        CountsPage(eyebrow: CountsText.repos, title: Text(verbatim: owner.login), lede: CountsText.ownerLede(owner),
                   marker: "whatCounts.org", editor: editor) {
            VStack(alignment: .leading, spacing: 0) {
                CountsToggle(title: CountsText.ownerSwitch(owner.login), isOn: Binding(
                    get: { owner.isOn },
                    set: { editor.request(.owner(owner.login, counts: $0), in: model) }
                ))
                .accessibilityIdentifier("whatCounts.org.switch")
                CountsText.laterRepos(owner.isOn)
                    .shippedFont(.message)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, Spacing.m)
                if !owner.repos.isEmpty {
                    Hairline()
                    ListSectionHeader(CountsText.repos)
                        .padding(.top, Spacing.card)
                        .padding(.bottom, Spacing.xxs)
                    // Lazy: an org can have hundreds.
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(owner.repos) { repo in
                            CountsToggle(title: Text(verbatim: repo.name),
                                         detail: today[repo.id].map(CountsText.shippedToday),
                                         isOn: Binding(
                                             get: { repo.counts },
                                             set: { editor.request(.repo(repo.fullName, counts: $0), in: model) }
                                         ))
                                .accessibilityIdentifier("whatCounts.repo.\(repo.id)")
                        }
                    }
                }
            }
        }
    }

    /// The org as the switches show it. One GitHub stopped listing while the
    /// page is open keeps its switch.
    private var owner: CountsOwner {
        let settings = editor.shown(model.settings, now: model.now)
        let id = login.lowercased()
        return CountsList.owners(settings, catalog: model.snapshot.repoCatalog).first { $0.id == id }
            ?? CountsOwner(login: login, isOn: settings.ownerSwitches[id]?.value ?? true, repos: [])
    }
}
