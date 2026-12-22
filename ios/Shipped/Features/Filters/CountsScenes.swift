// CountsScenes.swift
// Debug builds only: What counts' own pages, each opened alone.
#if DEBUG
import SwiftUI
import SharedKit

/// The Repos page alone. With `canUpdate` off, this device holds no token
/// for the fixture's first account until it is reauthorized.
struct CountsReposScene: View {
    var canUpdate = true

    @Environment(AppModel.self) private var model
    @State private var list = RepoListUpdate()

    var body: some View {
        CountsReposPage(list: list)
            .onAppear {
                guard let store = model.source as? FakeStore else { return }
                let missing = canUpdate ? [] : model.accounts.prefix(1).map(\.id)
                let accounts = FakeGitHubAccounts(model: model, reauthorizable: missing)
                Task { await list.open(FakeRepoListService(store: store, accounts: accounts), accounts: accounts) }
            }
    }
}

/// The sheet that asks before a change that locks apps again, alone, as
/// turning acme's api off brings it up.
struct CountsLockScene: View {
    var body: some View {
        CountsLockSheet(ask: .init(change: .repo("acme/api", counts: false),
                                   drop: CountsDrop(counted: 3, goal: 5, nothingCounts: false)),
                        confirm: {}, cancel: {})
    }
}

#Preview("Repos") { CountsReposScene().onFixture(.twoAccounts) }
#Preview("Can’t update the list") { CountsReposScene(canUpdate: false).onFixture(.repoListOld) }
#Preview("Nothing counts") { CountsReposScene().onFixture(.nothingCounts) }
#Preview("One org") { CountsOwnerPage(login: "acme").onFixture(.whatCountsMet) }
#Preview("Locks again") { CountsLockScene().onFixture(.whatCountsMet) }
#Preview("Branches") { CountsBranchesPage().onFixture(.whatCountsMet) }
#Preview("Pick a repo") { CountsRepoPicker { _ in }.onFixture(.whatCountsMet) }
#Preview("One repo’s rule") { CountsRepoRulePage(fullName: "mona/dotfiles").onFixture(.whatCountsMet) }
#endif
