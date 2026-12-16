// StreakEndedPage.swift
import SwiftUI
import SharedKit

/// "Streak ended", from its board: once, on the first open after a missed
/// counting day, with the streak that ended and the best one. "Got it"
/// marks it seen for good.
struct StreakEndedPage: View {
    let end: StreakEnd
    /// Today, for the date at the top.
    let day: DayKey?
    let now: Date
    let timeZone: TimeZone
    /// Whether today's goal is already met, so there is no "Ship today" to ask for.
    let todayMet: Bool
    let gotIt: () -> Void

    var body: some View {
        TodayPage { height in
            VStack(alignment: .leading, spacing: 0) {
                TodayDate.full(day, now: now, timeZone: timeZone)
                    .shippedFont(.eyebrow)
                    .foregroundStyle(.textSecondary)
                Spacer(minLength: Spacing.xl)
                // The sentence below says the number; this is the picture of it.
                Text(end.length, format: .number)
                    .shippedFont(.display)
                    .foregroundStyle(.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.3)
                    .accessibilityHidden(true)
                headline
                    .shippedFont(.headline)
                    .foregroundStyle(.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, Spacing.l)
                message
                    .shippedFont(.lede)
                    .foregroundStyle(.textSecondary)
                    .padding(.top, Spacing.m)
                Button(action: gotIt) {
                    Text("Got it", tableName: "Today", comment: "Streak ended: the button that closes it for good.")
                }
                .buttonStyle(.shippedPrimary)
                .accessibilityIdentifier("streakEnded.gotIt")
                .padding(.top, Spacing.xxl)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.vertical, Spacing.m)
            .frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
        }
        .background(.canvas)
        .testMarker("today.streakEnded")
    }

    private var headline: Text {
        switch end.missed {
        case .yesterday:
            return Text("Yesterday didn’t count.", tableName: "Today",
                        comment: "Streak ended: the headline, when yesterday was the missed day.")
        case .on(let missed):
            let weekday = TodayDate.weekday(missed, now: now, timeZone: timeZone)
            return Text("\(weekday) didn’t count.", tableName: "Today",
                        comment: "Streak ended: the headline, naming the missed day in the last week, as 'Monday'.")
        case .earlier:
            return Text("Your streak ended.", tableName: "Today",
                        comment: "Streak ended: the headline, when the missed day was over a week ago.")
        }
    }

    private var message: Text {
        let ended = Text("Your \(end.length)-day streak ended.", tableName: "Today",
                         comment: "Streak ended: the streak that ended, in days.")
        let best = end.wasTheBest
            ? Text("It’s your best yet.", tableName: "Today",
                   comment: "Streak ended: when the streak that ended is the longest so far.")
            : Text("Your best is still \(end.best).", tableName: "Today",
                   comment: "Streak ended: the longest streak so far, in days.")
        let space = Text(verbatim: " ")
        let message = ended + space + best
        guard !todayMet else { return message }
        return message + space + Text("Ship today to start a new one.", tableName: "Today",
                                      comment: "Streak ended: the last sentence, when today's goal isn't met yet.")
    }
}
