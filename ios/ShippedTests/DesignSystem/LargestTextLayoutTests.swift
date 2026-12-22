// LargestTextLayoutTests.swift
// Each shared part, laid out on a 390-point phone at the largest
// accessibility text size with long fixture strings, must fit the width and
// be at least as tall as its text wrapped at that size: if a part truncated
// a string to fewer lines, it would come out shorter. Text styles, and the
// paywall's arrow buttons, keep a long word whole on the narrowest phone.
import XCTest
import SwiftUI
import UIKit
import SharedKit
@testable import Shipped

@MainActor
final class LargestTextLayoutTests: XCTestCase {
    /// A 390-point phone less the screen margins.
    private let width: CGFloat = 390 - 2 * Spacing.screen
    /// The narrowest iPhone v1 runs on (iPhone SE, 375 points) less the
    /// screen margins.
    private let narrowWidth: CGFloat = 375 - 2 * Spacing.screen
    private let largest = UIContentSizeCategory.accessibilityExtraExtraExtraLarge

    private let longTitle = "Commits that name you as a co-author"
    private let longDetail = "Default branch only. 1 repo has its own rule, and it counts every branch."
    private let longMessage = "New commits may take a while to show up. They’ll count once GitHub is back."

    // MARK: - Helpers

    private func fittedSize<V: View>(_ view: V, width: CGFloat? = nil,
                                     size: DynamicTypeSize = .accessibility5) -> CGSize {
        let width = width ?? self.width
        let root = view
            .environment(\.dynamicTypeSize, size)
            .frame(width: width)
            .fixedSize(horizontal: false, vertical: true)
        let host = UIHostingController(rootView: root)
        return host.sizeThatFits(in: CGSize(width: width, height: 100_000))
    }

    /// The rect `string` takes in `style` at the largest size when wrapped
    /// to `width`.
    private func textRect(_ string: String, _ style: ShippedTextStyle, width: CGFloat) -> CGRect {
        let font = style.uiFont(at: largest)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .kern: style.tracking(at: font.pointSize),
        ]
        return (string as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes,
            context: nil
        )
    }

    /// The height `string` needs in `style` at the largest size when wrapped
    /// to `width`.
    private func wrappedHeight(_ string: String, _ style: ShippedTextStyle, width: CGFloat) -> CGFloat {
        ceil(textRect(string, style, width: width).height)
    }

    /// The width `string` takes on one line in `style` at the largest size.
    private func singleLineWidth(_ string: String, _ style: ShippedTextStyle) -> CGFloat {
        ceil(textRect(string, style, width: .greatestFiniteMagnitude).width)
    }

    private func lineHeight(_ style: ShippedTextStyle) -> CGFloat {
        style.uiFont(at: largest).lineHeight
    }

    /// Checks the fixture really wraps at this size, so the test means
    /// something.
    private func assertWraps(_ string: String, _ style: ShippedTextStyle, width: CGFloat,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertGreaterThan(wrappedHeight(string, style, width: width), lineHeight(style) * 1.5,
                             "fixture should wrap", file: file, line: line)
    }

    /// The text came out on one line: shorter than one and a half full-size
    /// lines, as a shrunk line is.
    private func assertOneLine(_ size: CGSize, _ style: ShippedTextStyle, _ message: String,
                               file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThan(size.height, lineHeight(style) * 1.5, message, file: file, line: line)
    }

    /// The part fits the width, and is at least 95% as tall as `minimum`
    /// (rounding differs a little between TextKit and SwiftUI).
    private func assertFits(_ size: CGSize, atLeast minimum: CGFloat,
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThanOrEqual(size.width, width + 0.5, "overflows the width", file: file, line: line)
        XCTAssertGreaterThanOrEqual(size.height, minimum * 0.95, "shorter than its text: truncated?",
                                    file: file, line: line)
    }

    // MARK: - Type

    func testHeadlineKeepsALongWordWhole() {
        let word = "distracting"
        let full = singleLineWidth(word, .headline)
        XCTAssertGreaterThan(full, narrowWidth, "fixture should be wider than the line")
        let size = fittedSize(Text(verbatim: word).shippedFont(.headline), width: narrowWidth)
        assertOneLine(size, .headline, "broke inside the word")
        // It shrinks only as far as the word needs.
        XCTAssertGreaterThanOrEqual(size.height, lineHeight(.headline) * narrowWidth / full * 0.95,
                                    "shrank more than the word needs")
    }

    func testEveryWholeWordStyleKeepsALongWordWhole() {
        let word = "responsibilities"
        let styles = ShippedTextStyle.all.filter(\.keepsWordsWhole)
        XCTAssertTrue(styles.contains(.button), "button labels should keep words whole")
        for style in styles {
            XCTAssertGreaterThan(singleLineWidth(word, style), narrowWidth, "\(style.name): fixture should be wider")
            let size = fittedSize(Text(verbatim: word).shippedFont(style), width: narrowWidth)
            assertOneLine(size, style, "\(style.name) broke inside the word")
        }
    }

    func testHeadlineWhoseWordsFitDoesNotShrink() {
        let string = "What’s on your mind today?"
        assertWraps(string, .headline, width: narrowWidth)
        let size = fittedSize(Text(verbatim: string).shippedFont(.headline), width: narrowWidth)
        assertFits(size, atLeast: wrappedHeight(string, .headline, width: narrowWidth))
    }

    func testHeadlineGrowsWithEverySize() {
        var previous: CGFloat = 0
        for size in DynamicTypeSize.allCases {
            let height = fittedSize(Text(verbatim: "Need a minute?").shippedFont(.headline),
                                    width: narrowWidth, size: size).height
            XCTAssertGreaterThan(height, previous, "\(size)")
            previous = height
        }
    }

    func testAScreensOwnLineLimitWins() {
        let size = fittedSize(Text(verbatim: longTitle).shippedFont(.headline).lineLimit(1), width: narrowWidth)
        assertOneLine(size, .headline, "the screen's limit of one line was lost")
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

    /// Every label drawn with `ArrowLabel` in a button: the paywall's and
    /// the trial reminder's.
    private let arrowLabels = [
        "Allow notifications", "Try again", "Continue",
        "Subscribe", "Start my free week", "Start my free trial",
    ]

    /// The height of the label's text in an arrow button on the narrowest
    /// phone at the largest size: the button less its vertical padding.
    private func arrowButtonTextHeight(_ label: String) -> CGFloat {
        let size = fittedSize(
            Button {} label: { ArrowLabel(Text(verbatim: label)) }
                .buttonStyle(ShippedButtonStyle(kind: .onBrand)),
            width: narrowWidth
        )
        return size.height - 2 * Spacing.m
    }

    func testArrowButtonLabelsKeepEachWordWhole() {
        // At the largest size "notifications" is wider than the text's
        // space in the button (the button's inside less the arrow), so the
        // label has to shrink to keep it whole.
        let arrow = UIImage(systemName: "arrow.right",
                            withConfiguration: UIImage.SymbolConfiguration(font: ShippedTextStyle.button.uiFont(at: largest)))
        let arrowWidth = arrow?.size.width ?? 0
        XCTAssertGreaterThan(arrowWidth, 0, "arrow should have a width")
        let textWidth = narrowWidth - 2 * Spacing.screen - Spacing.s - arrowWidth
        XCTAssertGreaterThan(singleLineWidth("notifications", .button), textWidth,
                             "fixture should be wider than the label's space")
        for label in arrowLabels {
            for word in label.split(separator: " ").map(String.init) {
                assertOneLine(CGSize(width: 0, height: arrowButtonTextHeight(word)), .button,
                              "\(label): broke inside “\(word)”")
            }
        }
    }

    func testAllowNotificationsWrapsBetweenItsWords() {
        // Whole words, each line at most full size: two lines at most,
        // where breaking "notifications" took three.
        let height = arrowButtonTextHeight("Allow notifications")
        XCTAssertLessThanOrEqual(height, 2 * lineHeight(.button) + 1, "broke inside a word")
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

    func testMessageCardWithALinkAndActions() {
        // The choices stack, so each has the card's whole width.
        let textWidth = width - 2 * Spacing.card
        let size = fittedSize(MessageCard(id: "card", Text(verbatim: longTitle), message: Text(verbatim: longMessage)) {
            Button {} label: { Text(verbatim: longTitle) }
        } actions: {
            Button {} label: { Text(verbatim: longTitle) }
            Button {} label: { Text(verbatim: longTitle) }
        })
        let text = wrappedHeight(longTitle, .emphasis, width: textWidth)
            + wrappedHeight(longMessage, .message, width: textWidth)
            + wrappedHeight(longTitle, .button, width: textWidth)
            + 2 * wrappedHeight(longTitle, .footnote, width: textWidth)
        assertFits(size, atLeast: text + 2 * Spacing.card)
    }

    func testTextButtonsWrap() {
        for kind in ShippedTextButtonKind.allCases {
            assertWraps(longTitle, kind.textStyle, width: width)
            let size = fittedSize(Button {} label: { Text(verbatim: longTitle) }
                .buttonStyle(ShippedTextButtonStyle(kind: kind)))
            assertFits(size, atLeast: wrappedHeight(longTitle, kind.textStyle, width: width))
        }
    }

    func testTextButtonsTakeTapsOn44PointsAtTheSmallestSize() {
        for kind in ShippedTextButtonKind.allCases {
            let button = Button {} label: { Text(verbatim: "Go") }
                .buttonStyle(ShippedTextButtonStyle(kind: kind))
                .environment(\.dynamicTypeSize, .xSmall)
                .fixedSize()
            let size = UIHostingController(rootView: button)
                .sizeThatFits(in: CGSize(width: 1_000, height: 1_000))
            XCTAssertGreaterThanOrEqual(size.width, Size.minimumHitTarget, "\(kind)")
            XCTAssertGreaterThanOrEqual(size.height, Size.minimumHitTarget, "\(kind)")
        }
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
