// SharedStoreConcurrencyTests.swift
import XCTest
@testable import SharedKit

/// Two writers raise the weights of two commits on the same day, one each,
/// a thousand times. A lost update would leave a weight short.
final class SharedStoreConcurrencyTests: StoreTestCase {
    static let rounds = 1_000

    private func seed() throws -> StoreKey<DayRecord> {
        let key = StoreKey.day(try day())
        try makeStore().update(key) { $0.commits = [try commit(1), try commit(2)] }
        return key
    }

    /// One round: raises commit `number`'s weight by one.
    private static func raise(_ number: Int, in store: SharedStore, key: StoreKey<DayRecord>) throws {
        try store.update(key) { record in
            guard let index = record.commits.firstIndex(where: { Int($0.id.rawValue, radix: 16) == number }) else {
                throw SharedStoreError.io("commit \(number) missing")
            }
            record.commits[index].weight += 1
        }
    }

    private func assertNoUpdateLost(_ key: StoreKey<DayRecord>, file: StaticString = #filePath, line: UInt = #line) throws {
        let weights = try makeStore().read(key).commits.map(\.weight)
        XCTAssertEqual(weights, [Self.rounds + 1, Self.rounds + 1], file: file, line: line)
    }

    private func runOnTwoThreads(_ stores: [SharedStore], key: StoreKey<DayRecord>) {
        let errors = Locked<[String]>([])
        DispatchQueue.concurrentPerform(iterations: 2) { worker in
            do {
                for _ in 0..<Self.rounds { try Self.raise(worker + 1, in: stores[worker], key: key) }
            } catch {
                errors.withLock { $0.append(String(describing: error)) }
            }
        }
        XCTAssertEqual(errors.withLock { $0 }, [])
    }

    func testTwoStoresOnTwoThreadsLoseNoUpdates() throws {
        let key = try seed()
        // Two stores over one folder share no in-process lock: only the
        // file lock keeps them apart, as it does two processes.
        runOnTwoThreads([try makeStore(), try makeStore()], key: key)
        try assertNoUpdateLost(key)
    }

    func testOneStoreOnTwoThreadsLosesNoUpdates() throws {
        let key = try seed()
        let store = try makeStore()
        runOnTwoThreads([store, store], key: key)
        try assertNoUpdateLost(key)
    }

    #if canImport(Darwin)
    private static let childVariable = "SHIPPED_STORE_TEST_CHILD"

    func testTwoProcessesLoseNoUpdates() throws {
        let key = try seed()
        let log = directory.appendingPathComponent("child.log")
        let pid = try spawnChild(log: log)
        var exited = false
        defer { if !exited { kill(pid, SIGKILL) } }

        // Start together: wait for the child to be ready, then say go.
        try waitFor(directory.appendingPathComponent("child-ready"), timeout: 60, log: log)
        _ = FileManager.default.createFile(atPath: directory.appendingPathComponent("go").path, contents: nil)
        let store = try makeStore()
        for _ in 0..<Self.rounds { try Self.raise(1, in: store, key: key) }

        let status = try waitForExit(pid, timeout: 120)
        exited = true
        XCTAssertEqual(status, 0, "child: \((try? String(contentsOf: log, encoding: .utf8)) ?? "no log")")
        try assertNoUpdateLost(key)
    }

    /// The child's half of `testTwoProcessesLoseNoUpdates`. It runs only in
    /// the process that test starts, which names the store's folder.
    func testChildProcessWriter() throws {
        guard let path = ProcessInfo.processInfo.environment[Self.childVariable] else { return }
        let folder = URL(fileURLWithPath: path)
        _ = FileManager.default.createFile(atPath: folder.appendingPathComponent("child-ready").path, contents: nil)
        try waitFor(folder.appendingPathComponent("go"), timeout: 60, log: nil)
        let store = try SharedStore.open(directory: folder)
        let key = StoreKey.day(try day())
        for _ in 0..<Self.rounds { try Self.raise(2, in: store, key: key) }
    }

    /// Starts this test bundle again in a new process, running only
    /// `testChildProcessWriter`, with its output in `log`.
    private func spawnChild(log: URL) throws -> pid_t {
        let executable = ProcessInfo.processInfo.arguments[0]
        let arguments = [executable, "-XCTest", "\(Self.self)/testChildProcessWriter",
                         Bundle(for: Self.self).bundlePath]
        // Without Xcode's session variables the child runs on its own.
        var environment = ProcessInfo.processInfo.environment.filter { name, _ in
            !name.hasPrefix("XCTest") && !name.hasPrefix("XCInject") && name != "DYLD_INSERT_LIBRARIES"
        }
        environment[Self.childVariable] = directory.path

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 1, log.path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        posix_spawn_file_actions_adddup2(&actions, 1, 2)

        let argv = arguments.map { strdup($0) } + [nil]
        let envp = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (argv + envp).forEach { free($0) } }
        var pid: pid_t = 0
        let result = posix_spawn(&pid, executable, &actions, nil, argv, envp)
        guard result == 0 else {
            throw SharedStoreError.io("posix_spawn \(arguments) failed: \(String(cString: strerror(result)))")
        }
        return pid
    }

    private func waitFor(_ file: URL, timeout: TimeInterval, log: URL?) throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !FileManager.default.fileExists(atPath: file.path) {
            guard Date() < deadline else {
                let output = log.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
                throw SharedStoreError.io("no \(file.lastPathComponent) after \(timeout)s. \(output)")
            }
            usleep(20_000)
        }
    }

    /// The child's exit status, or -1 if a signal ended it.
    private func waitForExit(_ pid: pid_t, timeout: TimeInterval) throws -> Int32 {
        let deadline = Date().addingTimeInterval(timeout)
        var status: Int32 = 0
        while true {
            let waited = waitpid(pid, &status, WNOHANG)
            if waited == pid { break }
            guard waited == 0 else { throw SharedStoreError.io("waitpid failed: errno \(errno)") }
            guard Date() < deadline else { throw SharedStoreError.io("the child is still running after \(timeout)s") }
            usleep(20_000)
        }
        return status & 0x7f == 0 ? (status >> 8) & 0xff : -1
    }
    #endif
}
