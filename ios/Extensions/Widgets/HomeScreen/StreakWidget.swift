import SwiftUI
import WidgetKit
import SharedKit

/// The streak in days, small, on black (#127). Tapping it opens Today.
struct StreakWidget: Widget {
    static let kind = "HomeScreenStreak"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: HomeScreenProvider()) { entry in
            StreakView(entry: entry)
        }
        .configurationDisplayName(HomeScreenCopy.streak)
        .description(HomeScreenCopy.streakDescription)
        .supportedFamilies([.systemSmall])
    }
}

/// The board's Streak: "Streak" and the mark, then the number in orange,
/// then "days". A day off shows the streak as it waits.
struct StreakView: View {
    let entry: HomeScreenEntry

    var body: some View {
        HomeScreenFrame(look: .dark, link: WidgetLink.today, sentence: HomeScreenCopy.streakSentence(entry.model)) {
            colors in
            let streak = entry.model?.streak ?? 0
            HomeScreenNumberStack(header: HomeScreenHeader(title: HomeScreenCopy.streak, colors: colors, isQuiet: true),
                                  message: HomeScreenCopy.message(entry.model)?.label,
                                  number: streak, caption: HomeScreenCopy.days(streak))
        }
    }
}
