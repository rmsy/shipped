// SettingsGoalPageTests.swift
// The goal's stepper on the narrowest phone. At the largest text size the
// buttons move below the number, so "5 commits a day" has the full width
// and breaks only between words. At the default size they stay either side.
import XCTest
import SwiftUI
import UIKit
import SharedKit
@testable import Shipped

@MainActor
final class SettingsGoalPageTests: XCTestCase {
    /// The narrowest iPhone v1 runs on (iPhone SE, 375 points) less the
    /// screen margins.
    private let narrowWidth: CGFloat = 375 - 2 * Spacing.screen
    private let locale = Locale(identifier: "en_US")
    private let words = "5 commits a day"

    private func fittedSize<V: View>(_ view: V, size: DynamicTypeSize) -> CGSize {
        let root = view
            .environment(\.dynamicTypeSize, size)
            .environment(\.locale, locale)
            .frame(width: narrowWidth)
            .fixedSize(horizontal: false, vertical: true)
        let host = UIHostingController(rootView: root)
        return host.sizeThatFits(in: CGSize(width: narrowWidth, height: 100_000))
    }

    private var stepper: some View { GoalStepper(goal: .constant(5)) }

    /// The number and the words, each laid out alone at the full width.
    private func valueHeight(size: DynamicTypeSize) -> CGFloat {
        let number = fittedSize(
            SettingsGoalPage.number(5, locale: locale).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5),
            size: size
        )
        let line = fittedSize(
            Text(verbatim: words).shippedFont(.rowValue).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true),
            size: size
        )
        return number.height + Spacing.xxs + line.height
    }

    /// A round button's side at a size, as the stepper's `@ScaledMetric` gives it.
    private func buttonSize(_ category: UIContentSizeCategory) -> CGFloat {
        UIFontMetrics(forTextStyle: .title1).scaledValue(
            for: Size.buttonHeight, compatibleWith: UITraitCollection(preferredContentSizeCategory: category)
        )
    }

    func testTheWordsBreakOnlyBetweenWordsAtTheLargestSize() {
        let style = ShippedTextStyle.rowValue
        let font = style.uiFont(at: .accessibilityExtraExtraExtraLarge)
        let button = buttonSize(.accessibilityExtraExtraExtraLarge)
        // The fixture means something: between the buttons, "commits" broke.
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .kern: style.tracking(at: font.pointSize)]
        let widest = ceil(("commits" as NSString).size(withAttributes: attributes).width)
        XCTAssertGreaterThan(widest, narrowWidth - 2 * button - 2 * Spacing.m,
                             "fixture should be wider than the space between the buttons")
        XCTAssertLessThan(widest, narrowWidth, "fixture should fit the full width")

        let size = fittedSize(stepper, size: .accessibility5)
        XCTAssertLessThanOrEqual(size.width, narrowWidth + 0.5, "overflows the width")
        // As tall as the number, the words at the full width and the
        // buttons below; broken inside words, it would be lines taller.
        let stacked = valueHeight(size: .accessibility5) + Spacing.m + button
        XCTAssertLessThanOrEqual(size.height, stacked + font.lineHeight / 2,
                                 "taller than the words at the full width: broke inside a word?")
        XCTAssertGreaterThanOrEqual(size.height, stacked - 1, "the buttons aren't below the number")
    }

    func testTheButtonsStayEitherSideAtTheDefaultSize() {
        let size = fittedSize(stepper, size: .large)
        let beside = max(buttonSize(.large), valueHeight(size: .large))
        XCTAssertEqual(size.height, beside, accuracy: 1, "the buttons moved off the number's sides")
    }
}
