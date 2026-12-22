// HistoryHeaderTests.swift
import SwiftUI
import XCTest
import SharedKit
@testable import Shipped

/// The selected day's header is one height for every day, so the grid under
/// it holds still while a finger runs across the days.
@MainActor
final class HistoryHeaderTests: XCTestCase {
    private let zone = TimeZone(identifier: "America/Chicago")!
    private let today = DayKey(year: 2026, month: 12, day: 17)!

    func testTheHeaderIsOneHeightForEveryDay() throws {
        // September has the longest dates, with a goal and counts of two
        // digits among counts of one, and a day with no record.
        let goal = 12
        let closes: [(Int, DayKind)] = [(0, .counting), (11, .counting), (30, .counting), (2, .dayOff), (1, .lapsed)]
        let records = (0..<28).map { offset -> DayRecord in
            let day = DayKey(year: 2026, month: 9, day: 3)!.adding(days: offset)!
            guard offset % 6 < closes.count else { return DayRecord(day: day) }
            let (count, kind) = closes[offset % 6]
            return DayRecord(day: day, close: DayClose(goal: goal, counted: count, kind: kind,
                                                       closedAt: day.noon(in: zone)))
        }
        let grid = HistoryGrid(records: records, today: today, firstWeekday: .sunday)
        let builder = HistoryDays(records: records, today: today, todayCount: 3, goal: goal, todayKind: .counting,
                                  firstDay: grid.firstDay)
        let september = Set(records.map(\.day))
        let days = builder.weeks(starting: grid.weekStarts).flatMap(\.days)
            .filter { september.contains($0.day) || $0.isToday }
        XCTAssertEqual(days.count, 29)

        let widestDays = builder.widestDays
        let sizes: [DynamicTypeSize] = [.xSmall, .large, .xxxLarge, .accessibility1, .accessibility3, .accessibility5]
        for phone: CGFloat in [375, 440] {
            let width = phone - Spacing.screen * 2
            for size in sizes {
                let views = days.map { day in
                    HistoryDayHeader(day: day, widestDays: widestDays, timeZone: zone)
                        .environment(\.dynamicTypeSize, size)
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .frame(width: width)
                }
                // One host, so the reserved height is laid out once a size.
                let host = UIHostingController(rootView: views[0])
                let heights = Set(views.map { view in
                    host.rootView = view
                    return host.sizeThatFits(in: CGSize(width: width, height: 100_000)).height
                })
                XCTAssertEqual(heights.count, 1, "\(phone) points wide at \(size): \(heights.sorted())")
            }
        }
    }
}
