// DayOffView.swift
import SwiftUI
import SharedKit

/// Today on a day that doesn't count, from the Day off board: apps open,
/// the streak kept, and when locking starts again. Commits made today still
/// show.
struct DayOffView: View {
    let state: TodayState
    let now: Date
    let timeZone: TimeZone

    var body: some View {
        TodayPage { height in
            VStack(alignment: .leading, spacing: 0) {
                TodayHeader(date: TodayDate.full(state.day, now: now, timeZone: timeZone), streak: state.streak)
                Spacer(minLength: Spacing.xl)
                VStack(alignment: .leading, spacing: Spacing.m) {
                    Text("Day off.", tableName: "Today", comment: "Today on a day that doesn't count: the headline.")
                        .shippedFont(.headline)
                        .foregroundStyle(.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    message
                        .shippedFont(.lede)
                        .foregroundStyle(.textSecondary)
                    if state.count > 0 {
                        Text("\(state.count) commits today", tableName: "Today",
                             comment: "Today on a day off: how many commits were made today anyway.")
                            .shippedFont(.footnote)
                            .foregroundStyle(.textSecondary)
                            .padding(.top, Spacing.l)
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.bottom, Spacing.xl)
            }
            .frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
        }
    }

    private var message: Text {
        let open = Text("Your apps are open today, and your streak is safe.", tableName: "Today",
                        comment: "Today on a day off: the first sentence.")
        guard case .dayOff(let back?) = state.phase, let today = state.day else { return open }
        let space = Text(verbatim: " ")
        if back == TodayCalendar.adding(1, to: today) {
            return open + space + Text("Back tomorrow.", tableName: "Today",
                                       comment: "Today on a day off, after the first sentence, when tomorrow counts.")
        }
        let weekday = TodayDate.weekday(back, now: now, timeZone: timeZone)
        return open + space + Text("Back on \(weekday).", tableName: "Today",
                                   comment: "Today on a day off, after the first sentence: the weekday locking starts again, as 'Monday'.")
    }
}
