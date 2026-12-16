// ScreenStub.swift
import SwiftUI
import SharedKit

/// What a screen shows until its ticket builds it: its name and the number
/// of the ticket. Each feature's stub uses it; the ticket replaces the stub.
struct ScreenStub: View {
    let title: Text
    let ticket: Int

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s) {
                title
                    .shippedFont(.screenTitle)
                    .foregroundStyle(.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("Built in #\(ticket)", tableName: "App",
                     comment: "On a screen not built yet: the GitHub issue that builds it, as '#112'.")
                    .shippedFont(.detail)
                    .foregroundStyle(.textSecondary)
                    // The accessibility audit skips a scene that shows this.
                    .accessibilityIdentifier("screen.stub")
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(Spacing.screen)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(.canvas)
    }
}
