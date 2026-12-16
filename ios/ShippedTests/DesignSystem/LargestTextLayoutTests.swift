// LargestTextLayoutTests.swift
// Each shared part, laid out on a 390-point phone at the largest
// accessibility text size with long fixture strings, must fit the width and
// be at least as tall as its text wrapped at that size: if a part truncated
// a string to fewer lines, it would come out shorter.
import XCTest
import SwiftUI
import UIKit
import SharedKit
@testable import Shipped

@MainActor
final class LargestTextLayoutTests: XCTestCase {
    /// A 390-point phone less the screen margins.
    private let width: CGFloat = 390 - 2 * Spacing.screen
    private let largest = UIContentSizeCategory.accessibilityExtraExtraExtraLarge

    private let longTitle = "Commits that name you as a co-author"
    private let longDetail = "Default branch only. 1 repo has its own rule, and it counts every branch."
    private let longMessage = "New commits may take a while to show up. They’ll count once GitHub is back."

    // MARK: - Helpers

    private func fittedSize<V: View>(_ view: V) -> CGSize {
        let root = view
            .environment(\.dynamicTypeSize, .accessibility5)
            .frame(width: width)
            .fixedSize(horizontal: false, vertical: true)
        let host = UIHostingController(rootView: root)
        return host.sizeThatFits(in: CGSize(width: width, height: 100_000))
    }

    /// The height `string` needs in `style` at the largest size when wrapped
    /// to `width`.
    private func wrappedHeight(_ string: String, _ style: ShippedTextStyle, width: CGFloat) -> CGFloat {
        let font = style.uiFont(at: largest)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .kern: font.pointSize * style.trackingEm,
        ]
        let rect = (string as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes,
            context: nil
        )
        return ceil(rect.height)
    }

    /// Checks the fixture really wraps at this size, so the test means
    /// something.
    private func assertWraps(_ string: String, _ style: ShippedTextStyle, width: CGFloat,
                             file: StaticString = #filePath, line: UInt = #line) {
        let lineHeight = style.uiFont(at: largest).lineHeight
        XCTAssertGreaterThan(wrappedHeight(string, style, width: width), lineHeight * 1.5,
                             "fixture should wrap", file: file, line: line)
    }

    /// The part fits the width, and is at least 95% as tall as `minimum`
    /// (rounding differs a little between TextKit and SwiftUI).
    private func assertFits(_ size: CGSize, atLeast minimum: CGFloat,
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThanOrEqual(size.width, width + 0.5, "overflows the width", file: file, line: line)
        XCTAssertGreaterThanOrEqual(size.height, minimum * 0.95, "shorter than its text: truncated?",
                                    file: file, line: line)
    }

    // MARK: - Parts

    func testValueRow() {
        // At accessibility sizes the value moves under the label, so each
        // has the full width.
        assertWraps(longTitle, .rowLabel, width: width)
        let size = fittedSize(ValueRow(Text(verbatim: longTitle), value: Text(verbatim: longDetail)))
        let text = wrappedHeight(longTitle, .rowLabel, width: width)
            + wrappedHeight(longDetail, .rowValue, width: width)
        assertFits(size, atLeast: text)
    }

    func testDetailRow() {
        assertWraps(longTitle, .title3, width: width)
        let size = fittedSize(DetailRow(Text(verbatim: longTitle), detail: Text(verbatim: longDetail)))
        let text = wrappedHeight(longTitle, .title3, width: width)
            + wrappedHeight(longDetail, .detail, width: width)
        assertFits(size, atLeast: text)
    }

    func testListOfRows() {
        let size = fittedSize(ShippedList {
            ValueRow(Text(verbatim: longTitle), value: Text(verbatim: "5 commits"))
            DetailRow(Text(verbatim: longTitle), detail: Text(verbatim: longDetail))
        })
        let text = wrappedHeight(longTitle, .rowLabel, width: width)
            + wrappedHeight(longTitle, .title3, width: width)
            + wrappedHeight(longDetail, .detail, width: width)
        assertFits(size, atLeast: text)
    }

    func testSectionHeaderAndToggleRow() {
        let header = fittedSize(ListSectionHeader(Text(verbatim: longDetail)))
        assertFits(header, atLeast: wrappedHeight(longDetail, .footnote, width: width))

        // The switch takes at least 51 points beside the label.
        let labelWidth = width - 51
        assertWraps(longTitle, .rowLabel, width: labelWidth)
        let toggle = fittedSize(ToggleRow(Text(verbatim: longTitle), isOn: .constant(true)))
        assertFits(toggle, atLeast: wrappedHeight(longTitle, .rowLabel, width: labelWidth))
    }

    func testButtons() {
        let labelWidth = width - 2 * Spacing.screen
        assertWraps(longTitle, .button, width: labelWidth)
        for kind in ShippedButtonKind.allCases {
            let size = fittedSize(
                Button {} label: { Text(verbatim: longTitle) }
                    .buttonStyle(ShippedButtonStyle(kind: kind))
            )
            assertFits(size, atLeast: wrappedHeight(longTitle, .button, width: labelWidth))
            XCTAssertGreaterThanOrEqual(size.height, Size.minimumHitTarget)
        }
    }

    func testStackedButtons() {
        let labelWidth = width - 2 * Spacing.screen
        let size = fittedSize(StackedButtons(
            primary: Button {} label: { Text(verbatim: longTitle) },
            secondary: Button {} label: { Text(verbatim: longTitle) }
        ))
        assertFits(size, atLeast: 2 * wrappedHeight(longTitle, .button, width: labelWidth) + Spacing.s)
    }

    func testMessageCard() {
        let textWidth = width - 2 * Spacing.card
        assertWraps(longMessage, .message, width: textWidth)
        let size = fittedSize(MessageCard(Text(verbatim: longTitle), message: Text(verbatim: longMessage)))
        let text = wrappedHeight(longTitle, .emphasis, width: textWidth)
            + wrappedHeight(longMessage, .message, width: textWidth)
        assertFits(size, atLeast: text)
    }

    func testBigCount() {
        // The unit moves under the number at accessibility sizes; the
        // number shrinks to fit rather than truncating.
        let size = fittedSize(BigCount(count: 1_482, goal: 5))
        let unit = wrappedHeight("of 5 commits", .countUnit, width: width)
        assertFits(size, atLeast: unit)
    }

    func testStreakCount() {
        let size = fittedSize(StreakCount(days: 1_482))
        let number = wrappedHeight("1,482", .emphasis, width: width)
        assertFits(size, atLeast: number)
    }

    func testHistoryCellKeepsItsSize() {
        let size = fittedSize(HistoryCell(level: .met, isGoalMet: true, isSelected: true))
        XCTAssertEqual(size.height, Size.historyCell, accuracy: 0.5)
    }
}
