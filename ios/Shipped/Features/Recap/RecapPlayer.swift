// RecapPlayer.swift
import SwiftUI
import SharedKit

/// Plays the recap by itself, by `RecapRules`: the first time Shipped is
/// in the foreground after today's goal is met, including the moment it is
/// met while Shipped is open. The tabs carry it (`.playsRecap()`), so it
/// never plays over onboarding or a problem screen.
private struct RecapPlayer: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    /// The day this process last showed it, so it doesn't play again
    /// before the "seen" write lands.
    @State private var shownToday: DayKey?

    func body(content: Content) -> some View {
        content.onChange(of: isDue, initial: true) { _, due in
            if due { play() }
        }
    }

    private var isDue: Bool {
        scenePhase == .active && model.recapPlays(.foreground, shownToday: shownToday)
    }

    private func play() {
        guard let day = model.today?.day,
              !router.layers.contains(where: { $0.route == .recap || $0.route == .afterTheGoal }) else {
            return
        }
        shownToday = day
        router.show(.recap)
    }
}

extension View {
    /// Plays today's recap when it is due. See `RecapRules`.
    func playsRecap() -> some View {
        modifier(RecapPlayer())
    }
}
