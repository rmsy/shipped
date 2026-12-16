// AfterTheGoalScreen.swift
import SwiftUI
import SharedKit

/// The pages after the goal on their own, without the recap before them.
/// With too little history for any of them, the recap shows instead.
struct AfterTheGoalScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        RecapSequence(content: model.recapContent, includesRecap: false)
            .testMarker("afterTheGoal")
    }
}

#if DEBUG
#Preview("Goal met") { AfterTheGoalScreen().onFixture(.goalMet) }
#Preview("Largest text") {
    AfterTheGoalScreen().onFixture(.goalMetThirty).environment(\.dynamicTypeSize, .accessibility5)
}
#endif
