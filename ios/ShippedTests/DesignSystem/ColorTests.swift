// ColorTests.swift
// The WCAG maths, and that every text colour reads at 4.5:1 or better on
// every background it is drawn on, in light, dark and Increase Contrast.
import XCTest
import UIKit
import SharedKit
@testable import Shipped

final class ColorMathTests: XCTestCase {
    func testHexComponents() {
        let orange = RGBA(0xFF9500)
        XCTAssertEqual(orange.red, 1)
        XCTAssertEqual(orange.green, 149.0 / 255, accuracy: 1e-9)
        XCTAssertEqual(orange.blue, 0)
        XCTAssertEqual(orange.alpha, 1)
    }

    func testLuminanceOfBlackAndWhite() {
        XCTAssertEqual(RGBA.black.relativeLuminance, 0, accuracy: 1e-9)
        XCTAssertEqual(RGBA.white.relativeLuminance, 1, accuracy: 1e-9)
    }

    func testContrastExtremesAndSymmetry() {
        XCTAssertEqual(RGBA.contrast(.black, on: .white), 21, accuracy: 1e-9)
        XCTAssertEqual(RGBA.contrast(.white, on: .black), 21, accuracy: 1e-9)
        XCTAssertEqual(RGBA.contrast(RGBA(0x777777), on: RGBA(0x777777)), 1, accuracy: 1e-9)
    }

    func testKnownContrastValues() {
        // Black on the brand orange, and the orange on white (the reason
        // brandText exists), checked against a WCAG calculator.
        XCTAssertEqual(RGBA.contrast(.black, on: RGBA(0xFF9500)), 9.55, accuracy: 0.01)
        XCTAssertEqual(RGBA.contrast(RGBA(0xFF9500), on: .white), 2.20, accuracy: 0.01)
    }

    func testTranslucentForegroundIsCompositedFirst() {
        // 60% black on white is #666666.
        let composited = RGBA.black.opacity(0.6).over(.white)
        XCTAssertEqual(composited.red, 0.4, accuracy: 1e-9)
        XCTAssertEqual(composited.alpha, 1)
        XCTAssertEqual(
            RGBA.contrast(RGBA.black.opacity(0.6), on: .white),
            RGBA.contrast(composited, on: .white),
            accuracy: 1e-9
        )
    }

    func testMixMatchesCSSColorMix() {
        // color-mix(in srgb, #FF9500 30%, #1C1C1E), from the History board.
        let mixed = RGBA(0xFF9500).mixed(into: RGBA(0x1C1C1E), fraction: 0.3)
        XCTAssertEqual(mixed.red * 255, 0.3 * 255 + 0.7 * 28, accuracy: 1e-6)
        XCTAssertEqual(mixed.green * 255, 0.3 * 149 + 0.7 * 28, accuracy: 1e-6)
        XCTAssertEqual(mixed.blue * 255, 0.7 * 30, accuracy: 1e-6)
    }

    func testTokenResolvesEachAppearance() {
        let token = ColorToken(
            "test",
            light: RGBA(0x111111),
            dark: RGBA(0x222222),
            lightIncreasedContrast: RGBA(0x333333),
            darkIncreasedContrast: RGBA(0x444444)
        )
        XCTAssertEqual(token.resolve(dark: false, increasedContrast: false), RGBA(0x111111))
        XCTAssertEqual(token.resolve(dark: true, increasedContrast: false), RGBA(0x222222))
        XCTAssertEqual(token.resolve(dark: false, increasedContrast: true), RGBA(0x333333))
        XCTAssertEqual(token.resolve(dark: true, increasedContrast: true), RGBA(0x444444))
    }

    func testIncreasedContrastDefaultsToTheStandardValue() {
        let token = ColorToken("test", light: .white, dark: .black)
        XCTAssertEqual(token.lightIncreasedContrast, .white)
        XCTAssertEqual(token.darkIncreasedContrast, .black)
    }

    func testDynamicUIColorFollowsTraits() {
        let token = ShippedColor.textPrimary
        let dark = UITraitCollection(traitsFrom: [
            UITraitCollection(userInterfaceStyle: .dark),
            UITraitCollection(accessibilityContrast: .normal),
        ])
        let light = UITraitCollection(traitsFrom: [
            UITraitCollection(userInterfaceStyle: .light),
            UITraitCollection(accessibilityContrast: .normal),
        ])
        var red: CGFloat = -1, green: CGFloat = -1, blue: CGFloat = -1, alpha: CGFloat = -1
        XCTAssertTrue(token.uiColor.resolvedColor(with: dark).getRed(&red, green: &green, blue: &blue, alpha: &alpha))
        XCTAssertEqual([red, green, blue, alpha], [1, 1, 1, 1])
        XCTAssertTrue(token.uiColor.resolvedColor(with: light).getRed(&red, green: &green, blue: &blue, alpha: &alpha))
        XCTAssertEqual([red, green, blue, alpha], [0, 0, 0, 1])
    }
}

final class ContrastTests: XCTestCase {
    private struct Pair {
        let text: ColorToken
        let background: ColorToken
    }

    /// Every pairing of a text colour with a background the design draws
    /// it on.
    private var textPairs: [Pair] {
        var pairs: [Pair] = []
        for background in [ShippedColor.canvas, ShippedColor.surface] {
            for text in [ShippedColor.textPrimary, ShippedColor.textSecondary, ShippedColor.brandText] {
                pairs.append(Pair(text: text, background: background))
            }
        }
        pairs.append(Pair(text: ShippedColor.onBrand, background: ShippedColor.brand))
        pairs.append(Pair(text: ShippedColor.onBrandSecondary, background: ShippedColor.brand))
        for kind in ShippedButtonKind.allCases {
            pairs.append(Pair(text: kind.tokens.foreground, background: kind.tokens.background))
        }
        return pairs
    }

    private let appearances: [(name: String, dark: Bool, increased: Bool)] = [
        ("light", false, false),
        ("dark", true, false),
        ("light, Increase Contrast", false, true),
        ("dark, Increase Contrast", true, true),
    ]

    func testEveryTextPairMeetsFourAndAHalfToOne() {
        for pair in textPairs {
            for appearance in appearances {
                let ratio = RGBA.contrast(
                    pair.text.resolve(dark: appearance.dark, increasedContrast: appearance.increased),
                    on: pair.background.resolve(dark: appearance.dark, increasedContrast: appearance.increased)
                )
                XCTAssertGreaterThanOrEqual(
                    ratio, 4.5,
                    "\(pair.text.name) on \(pair.background.name), \(appearance.name): \(ratio)"
                )
            }
        }
    }

    func testIncreaseContrastStrengthensSecondaryText() {
        for dark in [false, true] {
            let background = ShippedColor.canvas.resolve(dark: dark, increasedContrast: false)
            let standard = RGBA.contrast(ShippedColor.textSecondary.resolve(dark: dark, increasedContrast: false), on: background)
            let increased = RGBA.contrast(ShippedColor.textSecondary.resolve(dark: dark, increasedContrast: true), on: background)
            XCTAssertGreaterThan(increased, standard, "dark: \(dark)")
        }
    }

    func testFireRunsFromDeepOrangeToNearWhite() {
        XCTAssertEqual(ShippedColor.fire.count, 9)
        let luminance = ShippedColor.fire.map(\.light.relativeLuminance)
        XCTAssertEqual(luminance, luminance.sorted(), "Each step is lighter than the last.")
        XCTAssertEqual(ShippedColor.fire[3].light, ShippedColor.brand.light, "The middle of the ramp is the brand orange.")
        for token in ShippedColor.fire + ShippedColor.fireGlow {
            XCTAssertEqual(token.light, token.dark, "\(token.name) is the same in every appearance.")
        }
        XCTAssertEqual(ShippedColor.fireGlow.count, ShippedColor.fireGlowStops.count)
        XCTAssertEqual(ShippedColor.fireGlow.last?.light.alpha, 0, "The glow fades to nothing at its edge.")
    }

    func testBrandIsTheApprovedOrange() {
        XCTAssertEqual(ShippedColor.brand.light, RGBA(0xFF9500))
        XCTAssertEqual(ShippedColor.brand.dark, RGBA(0xFF9500))
    }
}
