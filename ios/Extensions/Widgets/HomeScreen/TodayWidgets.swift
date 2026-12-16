import AppIntents
import SwiftUI
import WidgetKit
import SharedKit

/// Today's count toward the goal, small, on the brand orange (#127). Tapping
/// it opens Today.
struct TodayWidget: Widget {
    static let kind = "HomeScreenToday"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: HomeScreenProvider()) { entry in
            TodaySmallView(entry: entry)
        }
        .configurationDisplayName(HomeScreenCopy.today)
        .description(HomeScreenCopy.todayDescription)
        .supportedFamilies([.systemSmall])
    }
}

/// Today's count beside the latest commits' first lines and what's left to
/// unlock, medium (#127). The lines are hidden until the user turns them on,
/// for Home Screens others see. Tapping it opens Today.
struct TodaysCommitsWidget: Widget {
    static let kind = "HomeScreenTodaysCommits"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: TodaysCommitsIntent.self,
                               provider: TodaysCommitsProvider()) { entry in
            TodayMediumView(entry: entry)
        }
        .configurationDisplayName(HomeScreenCopy.todaysCommits)
        .description(HomeScreenCopy.todaysCommitsDescription)
        .supportedFamilies([.systemMedium])
    }
}

/// The medium Today widget's one setting: whether it hides the commit
/// messages. On to start.
struct TodaysCommitsIntent: WidgetConfigurationIntent {
    static let title = LocalizedStringResource(
        "Today’s commits", table: "HomeScreen",
        comment: "Widget gallery: the medium Today widget's name, with the latest commits.")
    static let description = IntentDescription(LocalizedStringResource(
        "Today’s count and your latest commits.", table: "HomeScreen",
        comment: "Widget gallery: what the medium Today widget shows."))

    @Parameter(title: LocalizedStringResource(
        "Hide commit messages", table: "HomeScreen",
        comment: "Medium Today widget's setting: hide the commits' messages, for Home Screens others see."),
               default: true)
    var hidesMessages: Bool

    init() {}
}

struct TodaysCommitsProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> HomeScreenEntry {
        .example(at: .now)
    }

    func snapshot(for configuration: TodaysCommitsIntent, in context: Context) async -> HomeScreenEntry {
        HomeScreenTimeline.snapshot(isPreview: context.isPreview, hidesLines: configuration.hidesMessages)
    }

    func timeline(for configuration: TodaysCommitsIntent, in context: Context) async -> Timeline<HomeScreenEntry> {
        HomeScreenTimeline.timeline(from: .now, hidesLines: configuration.hidesMessages)
    }
}

/// The board's small Today: "Today" and the mark, then the count, then "of
/// 5", "Goal met" or "Day off".
struct TodaySmallView: View {
    let entry: HomeScreenEntry

    var body: some View {
        HomeScreenFrame(look: .brand, link: WidgetLink.today, sentence: HomeScreenCopy.todaySentence(entry.model)) {
            colors in
            VStack(alignment: .leading, spacing: 4) {
                HomeScreenHeader(title: HomeScreenCopy.today, colors: colors)
                if let message = HomeScreenCopy.message(entry.model) {
                    HomeScreenMessage(text: message, colors: colors)
                } else if let model = entry.model {
                    HomeScreenNumeral(model.counted, color: colors.number)
                    caption(model)
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(colors.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
    }

    private func caption(_ model: WidgetModel) -> Text {
        switch model.state {
        case .counting(_, let goal):
            return model.isGoalMet ? HomeScreenCopy.goalMet : HomeScreenCopy.of(goal)
        case .dayOff, .notSetUp, .subscriptionEnded:
            return HomeScreenCopy.dayOff
        }
    }
}

/// The board's medium Today: the mark, "Today" and the count on the left;
/// on the right the latest commits, newest first, and what's left to
/// unlock. With the messages hidden, each row shows when the commit counted.
/// At accessibility text sizes only the latest one fits.
struct TodayMediumView: View {
    let entry: HomeScreenEntry
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .footnote) private var markSide: CGFloat = 15

    var body: some View {
        HomeScreenFrame(look: .light, link: WidgetLink.today,
                        sentence: HomeScreenCopy.todaysCommitsSentence(entry.model, hidesLines: entry.hidesLines)) {
            colors in
            if let message = HomeScreenCopy.message(entry.model) {
                VStack(alignment: .leading, spacing: 4) {
                    header(colors)
                    HomeScreenMessage(text: message, colors: colors)
                }
            } else if let model = entry.model {
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 0) {
                        header(colors)
                        HomeScreenNumeral(model.counted, color: colors.number, size: 84)
                    }
                    .frame(maxHeight: .infinity, alignment: .leading)
                    .layoutPriority(1)
                    VStack(alignment: .leading, spacing: 0) {
                        rows(model, colors: colors)
                        Spacer(minLength: 4)
                        if let status = HomeScreenCopy.status(model) {
                            status
                                .font(.footnote.weight(.heavy))
                                .foregroundStyle(colors.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
    }

    private func header(_ colors: HomeScreenColors) -> some View {
        HStack(spacing: 7) {
            GridMarkView(colors.mark)
                .frame(width: markSide, height: markSide)
                .widgetAccentable()
            HomeScreenCopy.today
                .font(.footnote.weight(.heavy))
                .foregroundStyle(colors.secondary)
                .lineLimit(1)
        }
    }

    @ViewBuilder private func rows(_ model: WidgetModel, colors: HomeScreenColors) -> some View {
        let limit = typeSize.isAccessibilitySize ? 1 : WidgetModel.recentLimit
        if model.recent.isEmpty {
            HomeScreenCopy.goShip
                .font(.subheadline.weight(.bold))
                .foregroundStyle(colors.secondary)
                .padding(.vertical, 5)
        } else {
            ForEach(Array(model.recent.prefix(limit).enumerated()), id: \.offset) { _, commit in
                row(commit)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(colors.primary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 5)
                    .overlay(alignment: .bottom) {
                        colors.separator.frame(height: 1)
                    }
            }
        }
    }

    private func row(_ commit: WidgetCommit) -> Text {
        if !entry.hidesLines, let line = commit.line {
            return Text(verbatim: line)
        }
        return Text(commit.countedAt, format: .dateTime.hour().minute())
    }
}

/// What a widget says instead of its numbers, at the foot of the widget.
struct HomeScreenMessage: View {
    let text: Text
    let colors: HomeScreenColors

    var body: some View {
        text
            .font(.headline.weight(.heavy))
            .foregroundStyle(colors.primary)
            .lineLimit(3)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}

extension WidgetModel {
    /// Today's commits on a day with progress; 0 otherwise.
    var counted: Int {
        switch state {
        case .counting(let counted, _), .dayOff(let counted): return counted
        case .notSetUp, .subscriptionEnded: return 0
        }
    }
}
