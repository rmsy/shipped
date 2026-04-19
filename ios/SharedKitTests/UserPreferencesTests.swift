// UserPreferencesTests.swift
import XCTest
@testable import SharedKit

final class UserPreferencesTests: XCTestCase {
    func testDefaultIsGreenAuto() {
        let prefs = UserPreferences.default
        XCTAssertEqual(prefs.palette, .green)
        XCTAssertEqual(prefs.appearance, .auto)
    }

    func testJSONRoundTripPreservesAllFields() throws {
        let originals: [UserPreferences] = [
            UserPreferences(palette: .green, appearance: .auto),
            UserPreferences(palette: .blue, appearance: .light),
            UserPreferences(palette: .sunset, appearance: .dark),
        ]
        for original in originals {
            let data = try JSONEncoder().encode(original)
            let decoded = try JSONDecoder().decode(UserPreferences.self, from: data)
            XCTAssertEqual(decoded, original)
        }
    }

    func testPaletteKindIsCaseIterable() {
        XCTAssertEqual(PaletteKind.allCases, [.green, .blue, .sunset])
    }

    func testAppearanceModeIsCaseIterable() {
        XCTAssertEqual(AppearanceMode.allCases, [.auto, .light, .dark])
    }

    func testAppGroupStoragePersistsPreferences() {
        let defaults = UserDefaults(suiteName: "UserPrefsTests")!
        defaults.removePersistentDomain(forName: "UserPrefsTests")
        let storage = AppGroupStorage(defaults: defaults)

        XCTAssertEqual(storage.userPreferences, .default, "unset should return default")

        let custom = UserPreferences(palette: .sunset, appearance: .dark)
        storage.userPreferences = custom
        XCTAssertEqual(storage.userPreferences, custom)

        // Fresh reader against the same defaults must see the persisted value.
        let readerAgain = AppGroupStorage(defaults: defaults)
        XCTAssertEqual(readerAgain.userPreferences, custom)

        storage.wipeAll()
        XCTAssertEqual(storage.userPreferences, .default, "wipeAll clears preferences")
    }
}
