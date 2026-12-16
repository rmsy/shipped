// EmergencyPassScreen.swift
import SwiftUI

/// The emergency pass: one a week, hold to use, one hour.
///
/// A stub until #101, which builds it to match the design reference.
struct EmergencyPassScreen: View {
    var body: some View {
        ScreenStub(
            title: Text("Emergency pass", tableName: "EmergencyPass", comment: "Title of the Emergency pass screen."),
            ticket: 101
        )
    }
}
