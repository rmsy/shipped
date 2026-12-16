// RecapScreen.swift
import SwiftUI
import SharedKit

/// Today's recap, then the pages after the goal: played once a day by
/// `RecapPlayer`, and again whenever Today's met count is tapped. Opening
/// it marks today's recap seen, on every device.
struct RecapScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        RecapSequence(content: model.recapContent)
            .onAppear { model.markRecapSeen() }
            .testMarker("recap")
    }
}

#if DEBUG
#Preview("Goal met") { RecapScreen().onFixture(.goalMet) }
#Preview("Thirty commits") { RecapScreen().onFixture(.goalMetThirty) }
#Preview("Largest text") {
    RecapScreen().onFixture(.goalMet).environment(\.dynamicTypeSize, .accessibility5)
}
#endif
