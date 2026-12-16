// ShareScreen.swift
import SwiftUI

/// Share artwork for a streak, a day or a year.
///
/// A stub until #114, which builds it to match the design reference.
struct ShareScreen: View {
    let subject: ShareSubject

    var body: some View {
        ScreenStub(
            title: Text("Share", tableName: "Share", comment: "Title of the Share screen."),
            ticket: 114
        )
    }
}
