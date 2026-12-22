// CountsEditorTests.swift
import XCTest
import SharedKit
@testable import Shipped

/// Changes save at once, except one that locks apps again, which waits for
/// an answer.
@MainActor
final class CountsEditorTests: XCTestCase {
    private let editor = CountsEditor()

    private func model(_ fixture: Fixture = .whatCountsMet) -> AppModel {
        AppModel(source: FakeStore(fixture))
    }

    func testAChangeSavesAtOnceAndCountsTodayAgain() {
        let model = model(.twoAccounts)
        XCTAssertEqual(model.todayCount, 4)
        var finished = false
        editor.request(.repo("acme/web", counts: false), in: model) { finished = true }
        XCTAssertNil(editor.ask)
        XCTAssertTrue(finished)
        XCTAssertEqual(model.todayCount, 2)
    }

    func testCancellingChangesNothing() {
        let model = model()
        let before = model.settings
        var finished = false
        editor.request(.repo("acme/api", counts: false), in: model) { finished = true }
        XCTAssertEqual(editor.ask?.drop.counted, 3)
        XCTAssertFalse(Filters.includes(repo: "acme/api", settings: editor.shown(model.settings, now: model.now)),
                       "The switch shows as moved while the sheet asks")

        editor.cancel()
        editor.sheetClosed()
        XCTAssertNil(editor.ask)
        XCTAssertEqual(model.settings, before)
        XCTAssertEqual(editor.shown(model.settings, now: model.now), before, "The switch goes back")
        XCTAssertFalse(finished)
    }

    func testGoingAheadSavesThenFinishesOnceTheSheetIsGone() {
        let model = model()
        var finished = 0
        editor.request(.repoRule("mona/dotfiles", nil), in: model) { finished += 1 }
        editor.confirm(in: model)
        XCTAssertNil(editor.ask)
        XCTAssertEqual(model.todayCount, 3)
        XCTAssertEqual(finished, 0)
        // SwiftUI also reports the sheet's binding going to nil.
        editor.cancel()
        editor.sheetClosed()
        editor.sheetClosed()
        XCTAssertEqual(finished, 1)
    }

    func testAFailedSaveSaysSoAndChangesNothing() {
        let model = AppModel(source: ReadOnlyStore(.twoAccounts))
        let before = model.settings
        var finished = false
        editor.request(.coAuthored(false), in: model) { finished = true }
        XCTAssertTrue(editor.saveFailed)
        XCTAssertFalse(finished)
        XCTAssertEqual(model.settings, before)
    }

    /// A source whose saves fail.
    private final class ReadOnlyStore: AppDataSource {
        struct Full: Error {}
        private let store: FakeStore

        init(_ fixture: Fixture) { store = FakeStore(fixture) }

        var now: Date { store.now }
        var timeZone: TimeZone { store.timeZone }
        func load() throws -> AppSnapshot { try store.load() }
        func save(_ change: StoreChange) throws { throw Full() }
        func refresh() async {}
        func changes() -> AsyncStream<Void> { store.changes() }
    }
}
