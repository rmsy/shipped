// MotivationLinesView.swift
import SwiftUI
import SharedKit

/// Today's two lines under the count, as they sit on the fill: the first
/// line the picker chooses for the moment, and under it a line or a quote.
/// Today passes its count, goal, whether the goal is met and whether the
/// apps are already open for another reason; the rest of the moment, the
/// streak included, comes from the model.
struct MotivationLinesView: View {
    let count: Int
    let goal: Int
    let isGoalMet: Bool
    let appsAlreadyOpen: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        let moment = makeMoment()
        MotivationLinesContent(
            lines: moment.map { MotivationPicker.lines(for: $0, approved: .current) }
                ?? MotivationPicker.board(count: count, goal: goal, isGoalMet: isGoalMet,
                                          appsAlreadyOpen: appsAlreadyOpen),
            values: moment?.values ?? MotivationValues(remaining: max(goal - count, 0), streak: 0)
        )
    }

    /// The moment, once the model knows today and its streaks.
    private func makeMoment() -> MotivationMoment? {
        guard let interval = model.todayInterval, let streaks = model.streaks else { return nil }
        return MotivationMoment.make(
            interval: interval,
            now: model.now,
            timeZone: model.timeZone,
            count: count,
            goal: goal,
            isGoalMet: isGoalMet,
            days: model.days,
            settings: model.settings,
            streaks: streaks,
            appsAlreadyOpen: appsAlreadyOpen
        )
    }
}

/// The lines, drawn.
struct MotivationLinesContent: View {
    let lines: MotivationLines
    let values: MotivationValues

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            lines.headline.text(values)
                .shippedFont(.title)
                .foregroundStyle(.onBrand)
            switch lines.detail {
            case .line(let line):
                line.text(values)
                    .shippedFont(.lede)
                    .foregroundStyle(.onBrandSecondary)
            case .quote(let id):
                if let quote = Quotes.quote(id) { QuoteView(quote: quote) }
            case nil:
                EmptyView()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A quote and who said it.
struct QuoteView: View {
    let quote: Quote

    var body: some View {
        let words = quote.text(for: Locale.current.language.languageCode?.identifier)
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text("“\(words)”", tableName: "Motivation",
                 comment: "Today, second line once the goal is met: a quote, in quotation marks.")
                .shippedFont(.lede)
            Text("— \(quote.person)", tableName: "Motivation",
                 comment: "Under a quote on Today: who said it, as '— Linus Torvalds'.")
                .shippedFont(.detail)
        }
        .foregroundStyle(.onBrandSecondary)
    }
}

#if DEBUG
/// The lines alone on the fill, for the scene launcher. Launch with
/// `-MotivationShowsDrafts YES` to see the drafts as well.
struct MotivationScene: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            TodayLinesView(count: model.todayCount ?? 0, goal: model.goal, isGoalMet: model.isGoalMet ?? false)
                .padding(Spacing.screen)
        }
        .background(.brand)
        .testMarker("motivation")
    }
}

#Preview("3 of 5") { MotivationScene().onFixture(.threeOfFive) }
#Preview("Goal met") { MotivationScene().onFixture(.goalMet) }
#Preview("First day") { MotivationScene().onFixture(.firstDay) }
#endif
