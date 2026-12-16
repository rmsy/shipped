// SecondDeviceFlow.swift
import SwiftUI

/// Welcome back and finish setup, on a device that finds the user's data in
/// iCloud. It calls `AppModel.finishSetup()` at the end.
///
/// A stub until #106, which builds it to match the design reference.
struct SecondDeviceFlow: View {
    var body: some View {
        ScreenStub(
            title: Text("Welcome back", tableName: "SecondDevice", comment: "Title of the welcome back screen on a new device."),
            ticket: 106
        )
    }
}
