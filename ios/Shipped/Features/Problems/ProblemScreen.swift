// ProblemScreen.swift
import SwiftUI

/// When Shipped can't do its job: what is wrong, and the one action that
/// fixes it. The shell shows it in place of the tabs while `AppModel.problem`
/// names one.
///
/// A stub until #123, which builds it to match the design reference.
struct ProblemScreen: View {
    let problem: Problem

    var body: some View {
        ScreenStub(title: title, ticket: 123)
    }

    private var title: Text {
        switch problem {
        case .screenTimeOff:
            return Text("Screen Time access is off", tableName: "Problems",
                        comment: "Title of the screen shown when Screen Time access was turned off.")
        case .gitHubNotConnected:
            return Text("GitHub isn't connected", tableName: "Problems",
                        comment: "Title of the screen shown when no GitHub account is linked.")
        case .reconnectGitHub:
            return Text("Reconnect GitHub", tableName: "Problems",
                        comment: "Title of the screen shown when every GitHub account needs reconnecting.")
        }
    }
}
