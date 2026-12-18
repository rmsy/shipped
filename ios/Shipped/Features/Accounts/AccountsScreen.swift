// AccountsScreen.swift
import SharedKit
import SwiftUI

/// GitHub accounts in Settings, from its boards: each linked account with
/// what it shipped today, and "Add account". An account's row opens a menu
/// with "Remove account", which asks once. An account that needs
/// reconnecting shows "Not connected" with "Reconnect"; one whose key was
/// refused here or hasn't arrived on this device shows the same with
/// "Reauthorize GitHub". Adding ends on the "added" page.
///
/// Everything goes through the connect step (#102) as `GitHubAccounts`;
/// what changed reaches the list through the store. Removing the last
/// account is allowed: the app then shows "GitHub isn't connected" in place
/// of the tabs, and locks nothing.
struct AccountsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.gitHubAccounts) private var accountsOverride
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The action running now, one at a time.
    @State private var running: AccountAction?
    /// The last action that didn't simply work, and what it says.
    @State private var failed: (action: AccountAction, notice: AccountsNotice)?
    @State private var removing: AccountRow?
    @State private var added: Added?
    /// VoiceOver moves to a notice when one shows.
    @AccessibilityFocusState private var noticeFocused: Bool

    /// An account just added, for the "added" page.
    private struct Added: Identifiable {
        let account: LinkedAccount
        var id: GitHubUserID { account.id }
    }

    private var accounts: GitHubAccounts { accountsOverride ?? model.gitHubAccounts }

    private var rows: [AccountRow] {
        AccountsList.rows(settings: model.settings, today: model.today, timeZone: model.timeZone,
                          reauthorize: accounts.reauthorizable)
    }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    AccountsText.title
                        .shippedFont(.screenTitle)
                        .foregroundStyle(.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    ShippedList {
                        ForEach(rows) { row in
                            rowView(row)
                        }
                    }
                    .padding(.top, Spacing.s)
                    Spacer(minLength: Spacing.xl)
                    if let failed {
                        notice(failed.notice, retry: failed.action)
                            .padding(.bottom, Spacing.l)
                            .transition(.opacity)
                    }
                    Button {
                        run(.add)
                    } label: {
                        if running == .add {
                            ProgressView().tint(Color.canvas)
                        } else {
                            AccountsText.add
                        }
                    }
                    .buttonStyle(.shippedPrimary)
                    .accessibilityIdentifier("accounts.add")
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(.canvas)
        .disabled(running != nil)
        .shippedAnimation(Motion.fade, value: failed?.notice)
        .alert(AccountsText.removeTitle(removing?.login ?? ""), isPresented: Binding(
            get: { removing != nil },
            set: { if !$0 { removing = nil } }
        ), presenting: removing) { row in
            Button(role: .destructive) {
                run(.remove(row.id, login: row.login))
            } label: {
                AccountsText.remove
            }
            Button(role: .cancel) {} label: { AccountsText.cancel }
        } message: { _ in
            AccountsText.removeMessage
        }
        .fullScreenCover(item: $added) { added in
            AccountAddedScreen(login: added.account.login, linked: model.accounts.count) { self.added = nil }
        }
        .testMarker("accounts")
    }

    // MARK: Rows

    /// An account's name and second line, which opens its menu, and the
    /// action that fixes it when it needs one. At accessibility text sizes
    /// the action goes under the name.
    private func rowView(_ row: AccountRow) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.m))
        return layout {
            Menu {
                Button(role: .destructive) {
                    removing = row
                } label: {
                    Label { AccountsText.remove } icon: { Image(systemName: "trash") }
                }
            } label: {
                HStack(spacing: Spacing.s) {
                    DetailRow(AccountsText.login(row.login), detail: detail(row.status))
                    // Says the row opens a menu; left out where the width
                    // is the name's.
                    if !dynamicTypeSize.isAccessibilitySize {
                        Image(systemName: "ellipsis")
                            .shippedFont(.button)
                            .foregroundStyle(.textSecondary)
                            .accessibilityHidden(true)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint(AccountsText.menuHint)
            .accessibilityIdentifier("accounts.row.\(row.login)")
            if let fix = fix(row) {
                Button {
                    run(fix.action)
                } label: {
                    if running == fix.action {
                        ProgressView()
                    } else {
                        fix.title.underline().multilineTextAlignment(.leading)
                    }
                }
                .shippedFont(.button)
                .foregroundStyle(.textPrimary)
                .frame(minWidth: Size.minimumHitTarget, minHeight: Size.minimumHitTarget, alignment: .leading)
                .padding(.bottom, dynamicTypeSize.isAccessibilitySize ? Spacing.m : 0)
                .accessibilityIdentifier("accounts.fix.\(row.login)")
            } else if running == .remove(row.id, login: row.login) {
                ProgressView()
                    .frame(minWidth: Size.minimumHitTarget, minHeight: Size.minimumHitTarget)
            }
        }
    }

    private func detail(_ status: AccountRow.Status) -> Text? {
        switch status {
        case .shipped(let count): return count.map(AccountsText.shippedToday)
        case .reconnect, .reauthorize: return AccountsText.notConnected
        }
    }

    private func fix(_ row: AccountRow) -> (title: Text, action: AccountAction)? {
        switch row.status {
        case .shipped: return nil
        case .reconnect: return (AccountsText.reconnect, .reconnect(row.id, login: row.login))
        case .reauthorize: return (AccountsText.reauthorize, .reauthorize(row.id, login: row.login))
        }
    }

    // MARK: Notice

    private func notice(_ notice: AccountsNotice, retry action: AccountAction) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            AccountsText.notice(notice)
                .shippedFont(.message)
                .foregroundStyle(.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("accounts.notice")
                .accessibilityFocused($noticeFocused)
            // After a failed add, Add account itself tries again.
            if notice.canRetry, action != .add {
                Button {
                    run(action)
                } label: {
                    AccountsText.tryAgain
                }
                .buttonStyle(.shippedSecondary)
                .accessibilityIdentifier("accounts.retry")
            }
        }
    }

    // MARK: Running

    private func run(_ action: AccountAction) {
        guard running == nil else { return }
        running = action
        failed = nil
        let linked = Set(model.accounts.map(\.id))
        Task {
            let result: AccountsResult
            switch action {
            case .add:
                result = .after(await accounts.connect(), for: action, linkedBefore: linked)
            case .reconnect(let account, _):
                // The sign-in for that account, which can't link another by
                // mistake. If the App is no longer installed for it, the
                // whole connect step, which installs it.
                var outcome = await accounts.reauthorize(account)
                if outcome == .appNotInstalled { outcome = await accounts.connect() }
                result = .after(outcome, for: action, linkedBefore: linked)
            case .reauthorize(let account, _):
                result = .after(await accounts.reauthorize(account), for: action, linkedBefore: linked)
            case .remove(let account, let login):
                result = .after(await accounts.remove(account), removing: login)
            }
            running = nil
            failed = result.notice.map { (action, $0) }
            noticeFocused = result.notice != nil
            added = result.added.map(Added.init)
        }
    }
}

#if DEBUG
#Preview("Two accounts") { AccountsScreen().onFixture(.twoAccounts) }
#Preview("One to reconnect") { AccountsScreen().onFixture(.accountToReconnect) }
#endif
