// HistoryScreen.swift
import SwiftUI
import SharedKit

/// The History tab, from the History board: the selected day's date, count
/// and how it went, over a grid of weeks with today's at the bottom.
/// Tapping a day selects it; touching and holding, then dragging, runs the
/// board's lens across the days. Scrolling up loads older weeks, back to
/// the week Shipped was set up in.
struct HistoryScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @State private var selected: DayKey?
    @State private var shownWeeks = HistoryGrid.pageWeeks

    var body: some View {
        Group {
            if let today = model.todayInterval?.day, let kind = model.todayKind {
                content(today: today, kind: kind)
            } else {
                Color.clear
            }
        }
        .background(.canvas)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func content(today: DayKey, kind: DayKind) -> some View {
        let firstWeekday = Weekday(calendarWeekday: calendar.firstWeekday) ?? .monday
        let grid = HistoryGrid(records: model.days, today: today, firstWeekday: firstWeekday)
        let builder = HistoryDays(
            records: model.days,
            today: today,
            todayCount: model.todayCount,
            goal: model.goal,
            todayKind: kind,
            firstDay: grid.firstDay
        )
        let weeks = builder.weeks(starting: Array(grid.weekStarts.suffix(shownWeeks)))
        let days = weeks.flatMap(\.days)
        let selection = days.first { $0.day == selected && $0.isSelectable } ?? days.first(where: \.isToday)
        let labels = Self.labels(weeks, timeZone: model.timeZone, locale: locale)

        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text("History", tableName: "History", comment: "Title of the History tab.")
                    .shippedFont(.eyebrow)
                    .foregroundStyle(.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                if let selection {
                    HistoryDayHeader(day: selection, widestDays: builder.widestDays, timeZone: model.timeZone)
                        .padding(.top, Spacing.xl)
                }
                if grid.isNew {
                    Text(HistoryText.welcome)
                        .shippedFont(.lede)
                        .foregroundStyle(.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Spacing.l)
                        .accessibilityIdentifier("history.welcome")
                }
            }
            .padding(.horizontal, Spacing.screen)
            // The grid runs to the screen's edges and pads itself, so the
            // lens isn't clipped by its scroll view.
            HistoryWeeksView(
                weeks: weeks,
                selection: selection?.day ?? today,
                timeZone: model.timeZone,
                labels: labels,
                canLoadOlder: shownWeeks < grid.weekStarts.count,
                loadOlder: { shownWeeks += HistoryGrid.pageWeeks },
                select: { selected = $0 }
            )
        }
        .padding(.top, Spacing.m)
    }

    private static func labels(_ weeks: [HistoryWeek], timeZone: TimeZone, locale: Locale) -> HistoryLabels {
        var labels = HistoryLabels()
        for week in weeks {
            labels.weeks[week.start] = HistoryText.weekSummary(week, timeZone: timeZone, locale: locale)
            for day in week.days where day.isSelectable {
                labels.days[day.day] = HistoryText.sentence(day, timeZone: timeZone, locale: locale)
            }
        }
        return labels
    }
}

/// VoiceOver's sentence for each day that can be selected, and summary for
/// each week, by its first day.
struct HistoryLabels {
    var days: [DayKey: String] = [:]
    var weeks: [DayKey: String] = [:]
}

/// The selected day: its date, its count against that day's goal, and how
/// it went. Read by VoiceOver as one sentence. It is as tall as its tallest
/// day, so the grid under it doesn't move as the selection does.
struct HistoryDayHeader: View {
    let day: HistoryDay
    /// `HistoryDays.widestDays`.
    let widestDays: [HistoryDay]
    let timeZone: TimeZone

    @Environment(\.locale) private var locale

    var body: some View {
        ZStack(alignment: .topLeading) {
            HistoryHeaderHeight(days: widestDays, timeZone: timeZone, locale: locale)
                .equatable()
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                HistoryDayTitle(title: HistoryText.title(day, timeZone: timeZone, locale: locale))
                HistoryDayCount(day: day)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(HistoryText.sentence(day, timeZone: timeZone, locale: locale))
        .accessibilityIdentifier("history.selected")
    }

    /// The day's count, its last digit whole.
    static func count(_ value: Int, locale: Locale) -> some View {
        Text(trackedNumber: value.formatted(.number.locale(locale)))
            .shippedFont(.stat)
            .foregroundStyle(.textPrimary)
            .lineLimit(1)
    }
}

/// The header's height, drawn as nothing: its longest title over its widest
/// days, laid out on top of each other. Equatable, so a drag across the days
/// doesn't work them out again.
private struct HistoryHeaderHeight: View, Equatable {
    let days: [HistoryDay]
    let timeZone: TimeZone
    let locale: Locale

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            HistoryDayTitle(title: HistoryText.longestTitle(timeZone: timeZone, locale: locale))
            ZStack(alignment: .topLeading) {
                ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                    HistoryDayCount(day: day)
                }
            }
        }
        .hidden()
    }
}

private struct HistoryDayTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .shippedFont(.footnote)
            .foregroundStyle(.textSecondary)
    }
}

/// The selected day's count and how it went, side by side, or stacked at
/// accessibility sizes.
private struct HistoryDayCount: View {
    let day: HistoryDay

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // A hidden numeral keeps a day with no count's words where they are
        // on every other day.
        ZStack(alignment: .bottomLeading) {
            Text(0, format: .number)
                .shippedFont(.stat)
                .hidden()
            countAndStatus
        }
    }

    private var countAndStatus: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs))
            : AnyLayout(HStackLayout(alignment: .lastTextBaseline, spacing: Spacing.s))
        return layout {
            if let count = day.count {
                HistoryDayHeader.count(count, locale: locale)
                    .padding(.trailing, trackingTakenBack)
                Text(HistoryText.unit(day, count: count))
                    .shippedFont(.countUnit)
                    .foregroundStyle(.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let status = HistoryText.status(day) {
                Text(status)
                    .shippedFont(.footnote)
                    .foregroundStyle(day.isGoalMet ? Color.brandText : Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// `stat`'s tracking (negative) where the unit sits beside the count, as
    /// the count's trailing padding: the count no longer tracks after its
    /// last digit, so this pulls the unit back to where it was, as
    /// `BigCount.unitSpacing` does. Padding rather than the row's spacing,
    /// which also sits between the unit and the status.
    private var trackingTakenBack: CGFloat {
        guard !dynamicTypeSize.isAccessibilitySize else { return 0 }
        let style = ShippedTextStyle.stat
        return style.tracking(at: style.pointSize(at: UIContentSizeCategory(dynamicTypeSize)))
    }
}

/// The weeks, oldest at the top, scrolled to the bottom to start. The row
/// at the top loads the page of weeks before it as it scrolls into view.
struct HistoryWeeksView: View {
    let weeks: [HistoryWeek]
    let selection: DayKey
    let timeZone: TimeZone
    /// VoiceOver's sentence for each day and summary for each week, by day
    /// and by week start, made once per change of data rather than on
    /// every frame of a drag.
    let labels: HistoryLabels
    let canLoadOlder: Bool
    let loadOlder: () -> Void
    let select: (DayKey) -> Void

    @Environment(\.locale) private var locale
    @State private var layout = HistoryLayout.board
    /// Where a held finger is, in cells; `nil` when none is.
    @State private var finger: CGPoint?

    var body: some View {
        let centre = lensCentre
        ScrollView {
            LazyVStack(spacing: layout.rowSpacing) {
                ForEach(Array(weeks.enumerated()), id: \.element.id) { row, week in
                    weekRow(week, row: row, centre: centre)
                        .onAppear {
                            if row == 0, canLoadOlder { loadOlder() }
                        }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { location in
                pick(at: location)
            }
            .gesture(scrub)
            .shippedAnimation(Motion.select, value: centre)
            .haptic(.selection, trigger: selection)
            .padding(.vertical, Spacing.l)
            .padding(.horizontal, Spacing.screen)
            .accessibilityElement(children: .contain)
            .accessibilityChartDescriptor(HistoryChart(weeks: weeks, timeZone: timeZone, locale: locale))
            .accessibilityIdentifier("history.grid")
        }
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
        .scrollIndicators(.hidden)
        // Measured here, not on the weeks, which are never narrower than the
        // cells they already have.
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            layout = HistoryLayout(width: width - Spacing.screen * 2)
        }
    }

    /// The lens's centre, in cells: the finger, or the selected day.
    private var lensCentre: CGPoint {
        if let finger { return finger }
        for (row, week) in weeks.enumerated() {
            if let column = week.days.firstIndex(where: { $0.day == selection }) {
                return CGPoint(x: column, y: row)
            }
        }
        return CGPoint(x: -10, y: -10)
    }

    private func weekRow(_ week: HistoryWeek, row: Int, centre: CGPoint) -> some View {
        HStack(spacing: layout.columnSpacing) {
            ForEach(Array(week.days.enumerated()), id: \.element.id) { column, day in
                dayCell(day, row: row, column: column, centre: centre)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .zIndex(-abs(Double(row) - Double(centre.y)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(labels.weeks[week.start] ?? "")
    }

    private func dayCell(_ day: HistoryDay, row: Int, column: Int, centre: CGPoint) -> some View {
        let isSelected = day.day == selection
        let scale = day.isSelectable ? HistoryLayout.scale(row: row, column: column, centre: centre) : 1
        return HistoryDayCell(day: day, isSelected: isSelected, side: layout.side)
            .scaleEffect(scale)
            .zIndex(isSelected ? 1 : -abs(Double(column) - Double(centre.x)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(labels.days[day.day] ?? "")
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
            .accessibilityAction { select(day.day) }
            .accessibilityHidden(!day.isSelectable)
            .accessibilityIdentifier("history.day.\(day.day.rawValue)")
    }

    /// Touch and hold, then drag: the lens follows the finger and the day
    /// under it is selected. A quick swipe still scrolls.
    private var scrub: some Gesture {
        LongPressGesture(minimumDuration: 0.2)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
            .onChanged { value in
                guard case .second(true, let drag?) = value else { return }
                finger = layout.position(of: drag.location, rows: weeks.count)
                pick(at: drag.location)
            }
            .onEnded { _ in
                finger = nil
            }
    }

    /// Selects the day nearest `location`, unless it can't be selected or
    /// already is.
    private func pick(at location: CGPoint) {
        let cell = layout.cell(at: location, rows: weeks.count)
        guard weeks.indices.contains(cell.row), weeks[cell.row].days.indices.contains(cell.column) else { return }
        let day = weeks[cell.row].days[cell.column]
        if day.isSelectable, day.day != selection { select(day.day) }
    }
}

#if DEBUG
#Preview("A year") { HistoryScreen().onFixture(.yearOfHistory) }
#Preview("Three days") { HistoryScreen().onFixture(.threeDays) }
#Preview("Day off") { HistoryScreen().onFixture(.dayOff) }
#endif
