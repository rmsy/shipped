// TodayCards.swift
// Debug builds only: the "cards" scene, previews and UI tests.
#if DEBUG
import SwiftUI
import SharedKit

/// Every card Today's slot could pick from, all at once, where Today shows
/// only the most urgent (`TodayCardStack`). The scene launcher opens it as
/// "cards".
///
/// Without any `-remoteFlag` launch argument (`LaunchOptions`), Remote Config
/// is a sample with the outage banner and a message on, so the scene list and
/// the accessibility audit see both.
struct TodayCards: View {
    @Environment(AppModel.self) private var model
    @Environment(RemoteFlags.self) private var launchFlags
    @State private var sampleFlags = RemoteFlags.fixed(CardsSceneFlags.sample)

    private var flags: RemoteFlags { launchFlags.values.isEmpty ? sampleFlags : launchFlags }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.m) {
                ForEach(TodayCardSources.all.compactMap { $0(model, flags) }) { offer in
                    offer.card
                        .shippedTransition(.rise)
                }
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.m)
        }
        .environment(flags)
    }
}

/// The cards scene's Remote Config when the launch sets none.
enum CardsSceneFlags {
    static let sample: [String: String] = [
        RemoteFlag<Bool>.gitHubOutage.key: "true",
        RemoteFlag<String>.message.key: #"""
        {"id": "sample", "link": "https://github.com/rmsy/shipped",
         "copy": {"en": {"title": "Shipped is on the App Store", "text": "Tell a friend who ships."}}}
        """#,
    ]
}
#endif
