// StreakEndedPage.swift
import SwiftUI
import SharedKit

/// "Streak ended", from its board: once, on the first open after a missed
/// counting day, with the streak that ended and the best one. "Got it"
/// marks it seen for good, on every device. Today opens it (`Route.streakEnded`).
struct StreakEndedScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    /// The streak shown, kept so the page doesn't empty as "Got it" saves.
    @State private var shown: StreakEnd?

    var body: some View {
        let state = TodayState(TodayInput(model: model))
        Group {
            if let end = shown ?? state.ended {
                StreakEndedPage(end: end, day: state.day, now: model.now, timeZone: model.timeZone,
                                canStartToday: state.canStartStreakToday) { markSeen(end) }
            } else {
                // Nothing ended unseen (another device marked it): nothing to say.
                Color.clear.onAppear { router.dismiss() }
            }
        }
        .onAppear { shown = shown ?? state.ended }
    }

    /// Marks the ended streak seen and closes. If the store can't save yet,
    /// Today shows it again on the next launch, not before.
    private func markSeen(_ end: StreakEnd) {
        var markers = model.syncedMarkers
        markers.streakEndedSeen = Stamped<DayKey?>(end.lastDay, changedAt: model.source.now)
        try? model.save(.syncedMarkers(markers))
        router.dismiss()
    }
}

/// The page itself, from the Streak ended board.
struct StreakEndedPage: View {
    let end: StreakEnd
    /// Today, for the date at the top.
    let day: DayKey?
    let now: Date
    let timeZone: TimeZone
    /// Whether shipping today adds to a streak, so "Ship today" can be asked
    /// for: not on a day off, nor once today's goal is met.
    let canStartToday: Bool
    let gotIt: () -> Void

    @Environment(\.locale) private var locale

    var body: some View {
        TodayPage { height in
            VStack(alignment: .leading, spacing: 0) {
                TodayDate.full(day, now: now, timeZone: timeZone)
                    .shippedFont(.eyebrow)
                    .foregroundStyle(.textSecondary)
                Spacer(minLength: Spacing.xl)
                // The sentence below says the number; this is the picture of it.
                Self.number(end.length, locale: locale)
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

    /// The streak that ended, at display size, its last digit whole.
    static func number(_ value: Int, locale: Locale) -> some View {
        Text(trackedNumber: value.formatted(.number.locale(locale)))
            .shippedFont(.display)
            .foregroundStyle(.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.3)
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
        guard canStartToday else { return message }
        return message + space + Text("Ship today to start a new one.", tableName: "Today",
                                      comment: "Streak ended: the last sentence, on a counting day whose goal isn't met yet.")
    }
}
