// SharedStoreMemoryTests.swift
import XCTest
@testable import SharedKit

#if canImport(Darwin)
/// Extensions run under a memory cap of about 6 MB, and read today's record
/// on every shield and every push.
final class SharedStoreMemoryTests: StoreTestCase {
    func testReadingTodayWithAYearOnDiskCostsUnderOneMegabyte() throws {
        let days = try yearOfDays()
        let today = try XCTUnwrap(days.last)
        let writer = try makeStore()
        for key in days {
            let commits = try (0..<20).map { try commit($0 + 1) }
            try writer.write { try $0.write(.day(key), DayRecord(day: key, commits: commits)) }
        }

        let before = try footprint()
        let (store, record) = try autoreleasepool {
            let store = try SharedStore(directory: directory)
            return (store, try store.read(.day(today)))
        }
        let afterToday = try footprint()
        let year = try autoreleasepool { try store.days(in: days[0]...today) }
        let afterYear = try footprint()

        let cost = afterToday - before
        print("SharedStore memory, 365 days on disk: opening the store and reading today costs \(cost / 1024) KB "
            + "(footprint \(before / 1024) KB to \(afterToday / 1024) KB); reading every day then adds "
            + "\((afterYear - afterToday) / 1024) KB")
        XCTAssertEqual(record.commits.count, 20)
        XCTAssertEqual(year.count, 365)
        XCTAssertLessThan(cost, 1_000_000)
    }

    /// The 365 days up to December 15, 2026.
    private func yearOfDays() throws -> [DayKey] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let last = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 15)))
        return try (0..<365).reversed().map { offset in
            let date = try XCTUnwrap(calendar.date(byAdding: .day, value: -offset, to: last))
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            return try XCTUnwrap(DayKey(year: parts.year ?? 0, month: parts.month ?? 0, day: parts.day ?? 0))
        }
    }

    /// This process's memory footprint, as the system counts it against the
    /// extension cap.
    private func footprint() throws -> Int64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { throw SharedStoreError.io("task_info failed: \(result)") }
        return Int64(info.phys_footprint)
    }
}
#endif
