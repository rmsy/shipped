// ShareArtworkTests.swift
import SwiftUI
import UIKit
import XCTest
import SharedKit
@testable import Shipped

/// Each card renders to a sharp image of the same size, whatever its
/// numbers, the phone's appearance or the language.
@MainActor
final class ShareArtworkTests: XCTestCase {
    private let timeZone = TimeZone(identifier: "America/Chicago") ?? .gmt

    private var goalMet: ShareFacts {
        ShareFacts.fixture(.goalMet, counted: 5, timeZone: timeZone)
    }

    /// Four-digit and longer numbers, which the board doesn't draw.
    private var longNumbers: ShareFacts {
        var facts = goalMet
        facts.streak = 1_482
        facts.day?.commits = 12_345
        facts.day?.repos = 1_234
        facts.year?.commits = 1_234_567
        return facts
    }

    private func assertRendersFullSize(_ facts: ShareFacts, locale: Locale,
                                       file: StaticString = #filePath, line: UInt = #line) async throws {
        XCTAssertEqual(facts.cards, ShareCard.allCases, file: file, line: line)
        for card in ShareCard.allCases {
            let png = try await ShareExport(card: card, facts: facts, timeZone: timeZone, locale: locale).png()
            let decoded = try XCTUnwrap(UIImage(data: png)?.cgImage, "\(card)", file: file, line: line)
            XCTAssertEqual(decoded.width, 1080, "\(card)", file: file, line: line)
            XCTAssertEqual(decoded.height, 1920, "\(card)", file: file, line: line)
        }
    }

    func testEachCardRendersAt1080By1920() async throws {
        try await assertRendersFullSize(goalMet, locale: Locale(identifier: "en_US"))
    }

    func testLongNumbersAndOtherLanguagesRenderAtTheSameSize() async throws {
        try await assertRendersFullSize(longNumbers, locale: Locale(identifier: "en_US"))
        try await assertRendersFullSize(longNumbers, locale: Locale(identifier: "de_DE"))
        try await assertRendersFullSize(goalMet, locale: Locale(identifier: "ar"))
    }

    func testTheYearGridMarksADayOffAndALapsedDay() {
        // A busy day that wasn't held to the goal keeps its shade, gets its
        // mark and never the goal-met dot.
        for kind in [DayKind.dayOff, .lapsed] {
            let cell = HistoryCell(ShareFacts.Year.Cell(level: .high, isGoalMet: false, kind: kind), side: 8)
            XCTAssertEqual(cell.level, .high, "\(kind)")
            XCTAssertEqual(cell.kind, kind, "\(kind)")
            XCTAssertFalse(cell.isGoalMet, "\(kind)")
            XCTAssertFalse(cell.isToday, "\(kind)")
        }
        let met = HistoryCell(ShareFacts.Year.Cell(level: .met, isGoalMet: true, kind: .counting), side: 8)
        XCTAssertTrue(met.isGoalMet)
    }

    func testTheCardKeepsItsSizeAtTheLargestTextSize() {
        for card in ShareCard.allCases {
            let view = ShareArtwork(card: card, facts: longNumbers, timeZone: timeZone)
                .environment(\.dynamicTypeSize, .accessibility5)
            let size = UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: 390, height: 2_000))
            XCTAssertEqual(size, ShareArtwork.size, "\(card)")
        }
    }

    func testVoiceOverReadsEachCardAsOneLine() throws {
        let english = Locale(identifier: "en_US")
        let past = try XCTUnwrap(DayKey(year: 2026, month: 12, day: 14))
        func label(_ card: ShareCard, _ facts: ShareFacts) -> String {
            ShareArtwork(card: card, facts: facts, timeZone: timeZone).spokenLabel(locale: english)
        }
        let facts = ShareFacts(
            streak: 10,
            day: ShareFacts.Day(day: past, isToday: true, commits: 5, repos: 2),
            year: ShareFacts.Year(year: 2026, commits: 1_482, cells: [])
        )
        XCTAssertEqual(label(.streak, facts), "Streak: 10 days in a row")
        XCTAssertEqual(label(.day, facts), "Today: 5 commits in 2 repos")
        XCTAssertEqual(label(.year, facts), "2026: 1,482 commits")

        var pastDay = facts
        pastDay.day?.isToday = false
        XCTAssertEqual(label(.day, pastDay), "Monday, December 14: 5 commits in 2 repos")

        let one = ShareFacts(
            streak: 1,
            day: ShareFacts.Day(day: past, isToday: true, commits: 1, repos: 1),
            year: ShareFacts.Year(year: 2026, commits: 1, cells: [])
        )
        XCTAssertEqual(label(.streak, one), "Streak: 1 day in a row")
        XCTAssertEqual(label(.day, one), "Today: 1 commit in 1 repo")
        XCTAssertEqual(label(.year, one), "2026: 1 commit")
    }

    func testTheArtIsTheSameInLightAndDark() throws {
        func pixels(_ card: ShareCard, _ scheme: ColorScheme) throws -> Data {
            let view = ShareArtwork(card: card, facts: goalMet, timeZone: timeZone)
                .environment(\.colorScheme, scheme)
            let image = try XCTUnwrap(ImageRenderer(content: view).uiImage)
            return try XCTUnwrap(image.pngData())
        }
        for card in ShareCard.allCases {
            XCTAssertEqual(try pixels(card, .light), try pixels(card, .dark), "\(card)")
        }
    }
}
