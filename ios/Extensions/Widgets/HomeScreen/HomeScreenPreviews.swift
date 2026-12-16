import SwiftUI
import WidgetKit
import SharedKit

// Every widget in every state, as the ticket's tests ask: nothing yet, 3 of
// 5, met, 7 of 5, a day off, not set up, the subscription ended, and the
// store unreadable. Step through the timeline in the canvas to see each, and
// switch the canvas to tinted or clear, StandBy, dark and the largest text
// sizes from its settings.

#Preview("Today", as: .systemSmall) {
    TodayWidget()
} timeline: {
    HomeScreenEntry.preview(.counting(counted: 0, goal: 5))
    HomeScreenEntry.preview(.counting(counted: 3, goal: 5), streak: 12)
    HomeScreenEntry.preview(.counting(counted: 5, goal: 5), streak: 13)
    HomeScreenEntry.preview(.counting(counted: 7, goal: 5), streak: 13)
    HomeScreenEntry.preview(.dayOff(counted: 2), streak: 12)
    HomeScreenEntry.preview(.notSetUp)
    HomeScreenEntry.preview(.subscriptionEnded)
    HomeScreenEntry(date: .now, model: nil, week: nil)
}

#Preview("Today's commits, hidden", as: .systemMedium) {
    TodaysCommitsPreviewWidget()
} timeline: {
    HomeScreenEntry.preview(.counting(counted: 0, goal: 5))
    HomeScreenEntry.preview(.counting(counted: 3, goal: 5), streak: 12)
    HomeScreenEntry.preview(.counting(counted: 5, goal: 5), streak: 13)
    HomeScreenEntry.preview(.counting(counted: 7, goal: 5), streak: 13)
    HomeScreenEntry.preview(.dayOff(counted: 2), streak: 12)
    HomeScreenEntry.preview(.notSetUp)
    HomeScreenEntry.preview(.subscriptionEnded)
    HomeScreenEntry(date: .now, model: nil, week: nil)
}

#Preview("Today's commits, shown", as: .systemMedium) {
    TodaysCommitsPreviewWidget()
} timeline: {
    HomeScreenEntry.preview(.counting(counted: 0, goal: 5), hidesLines: false)
    HomeScreenEntry.preview(.counting(counted: 3, goal: 5), streak: 12, hidesLines: false)
    HomeScreenEntry.preview(.counting(counted: 7, goal: 5), streak: 13, hidesLines: false)
    HomeScreenEntry.preview(.counting(counted: 2, goal: 5), lines: false, hidesLines: false)
    HomeScreenEntry.preview(.dayOff(counted: 2), streak: 12, hidesLines: false)
}

#Preview("Streak", as: .systemSmall) {
    StreakWidget()
} timeline: {
    HomeScreenEntry.preview(.counting(counted: 0, goal: 5))
    HomeScreenEntry.preview(.counting(counted: 3, goal: 5), streak: 12)
    HomeScreenEntry.preview(.counting(counted: 5, goal: 5), streak: 13)
    HomeScreenEntry.preview(.counting(counted: 7, goal: 5), streak: 13)
    HomeScreenEntry.preview(.dayOff(counted: 2), streak: 12)
    HomeScreenEntry.preview(.notSetUp)
    HomeScreenEntry.preview(.subscriptionEnded)
    HomeScreenEntry(date: .now, model: nil, week: nil)
    HomeScreenEntry.preview(.counting(counted: 5, goal: 5), streak: 1)
    HomeScreenEntry.preview(.counting(counted: 5, goal: 5), streak: 1_000)
}

#Preview("This week", as: .systemMedium) {
    WeekWidget()
} timeline: {
    HomeScreenEntry.preview(.counting(counted: 0, goal: 5))
    HomeScreenEntry.preview(.counting(counted: 3, goal: 5), streak: 12)
    HomeScreenEntry.preview(.counting(counted: 5, goal: 5), streak: 13)
    HomeScreenEntry.preview(.counting(counted: 7, goal: 5), streak: 13)
    HomeScreenEntry.preview(.dayOff(counted: 2), streak: 12)
    HomeScreenEntry.preview(.notSetUp)
    HomeScreenEntry.preview(.subscriptionEnded)
    HomeScreenEntry(date: .now, model: nil, week: nil)
}

/// Today's commits as a static widget, for the previews above: the timeline
/// entries carry the setting, so the previews don't need the intent.
private struct TodaysCommitsPreviewWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: TodaysCommitsWidget.kind, provider: HomeScreenProvider()) { entry in
            TodayMediumView(entry: entry)
        }
        .supportedFamilies([.systemMedium])
    }
}
