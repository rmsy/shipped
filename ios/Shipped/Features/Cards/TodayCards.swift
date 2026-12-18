// TodayCards.swift
// Debug builds only: the "cards" scene, previews and UI tests.
#if DEBUG
import SwiftUI
import SharedKit

/// Every card Today's slot could pick from, all at once, where Today shows
/// only the most urgent (`TodayCardStack`). The scene launcher opens it as
/// "cards".
///
/// Remote Config comes from `-remoteFlag <key> <value>` launch arguments,
/// any number of them; without any, from a sample with the outage banner
/// and a message on, so the scene list and the accessibility audit see
/// both.
struct TodayCards: View {
    @Environment(AppModel.self) private var model
    @State private var flags = CardsSceneFlags.current()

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

/// The cards scene's Remote Config values.
enum CardsSceneFlags {
    static let sample: [String: String] = [
        RemoteFlag<Bool>.gitHubOutage.key: "true",
        RemoteFlag<String>.message.key: #"""
        {"id": "sample", "link": "https://github.com/rmsy/shipped",
         "copy": {"en": {"title": "Shipped is on the App Store", "text": "Tell a friend who ships."}}}
        """#,
    ]

    @MainActor static func current() -> RemoteFlags {
        .fixed(values(from: ProcessInfo.processInfo.arguments) ?? sample)
    }

    /// Each `-remoteFlag <key> <value>`, or `nil` when there are none.
    static func values(from arguments: [String]) -> [String: String]? {
        var values: [String: String] = [:]
        var index = arguments.startIndex
        while index < arguments.endIndex {
            if arguments[index] == "-remoteFlag", index + 2 < arguments.endIndex {
                values[arguments[index + 1]] = arguments[index + 2]
                index += 3
            } else {
                index += 1
            }
        }
        return values.isEmpty ? nil : values
    }
}
#endif
