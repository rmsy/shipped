// AccountsText.swift
import SharedKit
import SwiftUI

/// GitHub accounts' words, all placeholders until Isaac approves them (#129).
enum AccountsText {
    static var title: Text {
        Text("GitHub accounts", tableName: "Accounts",
             comment: "Title of the GitHub accounts screen in Settings.")
    }

    static var add: Text {
        Text("Add account", tableName: "Accounts",
             comment: "GitHub accounts: the button that connects another GitHub account.")
    }

    static var tryAgain: Text {
        Text("Try again", tableName: "Accounts",
             comment: "GitHub accounts: under a message, the button that repeats what failed.")
    }

    static var notConnected: Text {
        Text("Not connected", tableName: "Accounts",
             comment: "GitHub accounts: an account's second line when it needs reconnecting.")
    }

    static var reconnect: Text {
        Text("Reconnect", tableName: "Accounts",
             comment: "GitHub accounts: beside an account that needs reconnecting, the action that reconnects it.")
    }

    static var reauthorize: Text {
        Text("Reauthorize GitHub", tableName: "Accounts",
             comment: "GitHub accounts: beside an account that doesn't work on this device yet, the action that signs in to GitHub again here.")
    }

    static var remove: Text {
        Text("Remove account", tableName: "Accounts",
             comment: "GitHub accounts: in an account's menu and its confirmation, the action that removes it.")
    }

    static var cancel: Text {
        Text("Cancel", tableName: "Accounts",
             comment: "GitHub accounts: in the remove confirmation, the button that keeps the account.")
    }

    static var done: Text {
        Text("Done", tableName: "Accounts",
             comment: "Account added: the button that goes back to GitHub accounts.")
    }

    static var gitHub: Text {
        Text("GitHub", tableName: "Accounts",
             comment: "Account added: the small label at the top of the page.")
    }

    static var removeMessage: Text {
        Text("Its commits stop counting on all your devices. Your history stays.", tableName: "Accounts",
             comment: "GitHub accounts: the remove confirmation's message.")
    }

    static var menuHint: Text {
        Text("Shows a menu with Remove account.", tableName: "Accounts",
             comment: "GitHub accounts: VoiceOver hint on an account's row.")
    }

    /// A GitHub username, kept on one line: its hyphens don't break, so at
    /// large text sizes the title style shrinks it rather than splitting it.
    /// VoiceOver reads it as typed.
    static func login(_ login: String) -> Text {
        Text(verbatim: unbroken(login)).accessibilityLabel(Text(verbatim: login))
    }

    /// `login` with non-breaking hyphens.
    static func unbroken(_ login: String) -> String {
        login.replacingOccurrences(of: "-", with: "\u{2011}")
    }

    static func shippedToday(_ count: Int) -> Text {
        Text("\(count) commits today", tableName: "Accounts",
             comment: "GitHub accounts: an account's second line, its commits counted today, as '3 commits today'.")
    }

    static func removeTitle(_ login: String) -> Text {
        Text("Remove \(login)?", tableName: "Accounts",
             comment: "GitHub accounts: the remove confirmation's title, with the account's GitHub username.")
    }

    static func added(_ login: String) -> Text {
        Text("\(login) added.", tableName: "Accounts",
             comment: "Account added: the headline, with the account's GitHub username.")
    }

    /// The line under "added": `count` is the number of linked accounts now.
    static func addedMessage(accounts count: Int) -> Text {
        switch count {
        case ...1:
            return Text("Its commits count toward your daily goal.", tableName: "Accounts",
                        comment: "Account added: the line under the headline when it is the only linked account.")
        case 2:
            return Text("Commits from both accounts count toward your daily goal.", tableName: "Accounts",
                        comment: "Account added: the line under the headline when two accounts are linked.")
        default:
            return Text("Commits from all \(count) accounts count toward your daily goal.", tableName: "Accounts",
                        comment: "Account added: the line under the headline when three or more accounts are linked, as 'all 3 accounts'.")
        }
    }

    static func notice(_ notice: AccountsNotice) -> Text {
        switch notice {
        case .alreadyLinked(let login):
            return Text("\(login) is already connected.", tableName: "Accounts",
                        comment: "GitHub accounts: after adding an account that was already linked, with its GitHub username.")
        case .appNotInstalled:
            return Text("Install Shipped’s GitHub App on that account, then try again.", tableName: "Accounts",
                        comment: "GitHub accounts: after connecting an account that has no installation of Shipped's GitHub App.")
        case .removeFailed(let login):
            return Text("Couldn’t remove \(login). Try again.", tableName: "Accounts",
                        comment: "GitHub accounts: after removing an account failed, with its GitHub username.")
        case .connectFailed(let failure, let login):
            return connectFailed(failure, login: login)
        }
    }

    private static func connectFailed(_ failure: GitHubConnect.Failure, login: String?) -> Text {
        switch failure {
        case .offline:
            return Text("You’re offline. Try again once you’re connected.", tableName: "Accounts",
                        comment: "GitHub accounts: connecting failed with no connection.")
        case .gitHubRefused:
            return Text("GitHub didn’t sign you in. Try again.", tableName: "Accounts",
                        comment: "GitHub accounts: GitHub refused the sign-in.")
        case .signInFailed:
            return Text("Signing in didn’t finish. Try again.", tableName: "Accounts",
                        comment: "GitHub accounts: the sign-in came back wrong or couldn't open.")
        case .otherAccount:
            if let login {
                return Text("Sign in to GitHub as \(login), then try again.", tableName: "Accounts",
                            comment: "GitHub accounts: reauthorizing signed in as another account, with the username to sign in as.")
            }
            return Text("Sign in to GitHub as that account, then try again.", tableName: "Accounts",
                        comment: "GitHub accounts: reconnecting signed in as another account.")
        case .tryLater:
            return Text("Too many tries. Try again in a few minutes.", tableName: "Accounts",
                        comment: "GitHub accounts: connecting was refused for too many tries.")
        case .server, .notSaved:
            return Text("Couldn’t connect the account. Try again.", tableName: "Accounts",
                        comment: "GitHub accounts: connecting failed on Shipped's side or couldn't be saved here.")
        case .notLinked:
            return Text("That account is no longer connected.", tableName: "Accounts",
                        comment: "GitHub accounts: reauthorizing an account that was removed meanwhile.")
        }
    }
}
