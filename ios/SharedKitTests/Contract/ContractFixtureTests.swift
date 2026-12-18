// ContractFixtureTests.swift
import XCTest
@testable import SharedKit

/// Every fixture in contract/fixtures/ decodes into its Swift type and
/// encodes back to the same JSON. The Worker's Vitest suite decodes the
/// same files with its Zod schemas (worker/test/contract.test.ts).
final class ContractFixtureTests: XCTestCase {
    /// Each fixture folder and how to round-trip one of its files.
    private static let formats: [String: (Data) throws -> Data] = [
        "push-payload": roundTrip(PushPayload.self),
        "log-response": roundTrip(LogResponse.self),
        "connect-request": roundTrip(ConnectRequest.self),
        "connect-response": roundTrip(ConnectResponse.self),
        "refresh-request": roundTrip(RefreshRequest.self),
        "refresh-response": roundTrip(RefreshResponse.self),
        "register-request": roundTrip(RegisterRequest.self),
        "register-response": roundTrip(RegisterResponse.self),
        "device-state-request": roundTrip(DeviceStateRequest.self),
        "error-body": roundTrip(ErrorBody.self),
    ]

    /// GitHub's own deliveries (#84): not one of our formats.
    private static let githubFolder = "github"

    private static func roundTrip<T: Codable>(_: T.Type) -> (Data) throws -> Data {
        { data in
            let value = try ContractCoding.decoder().decode(T.self, from: data)
            return try ContractCoding.wireEncoder().encode(value)
        }
    }

    static var fixturesDirectory: URL {
        // ios/SharedKitTests/Contract/ContractFixtureTests.swift → repo root.
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("contract/fixtures")
    }

    private func fixtures() throws -> [String: [URL]] {
        let fm = FileManager.default
        var byFolder: [String: [URL]] = [:]
        for folder in try fm.contentsOfDirectory(atPath: Self.fixturesDirectory.path)
        where folder != Self.githubFolder && !folder.hasPrefix(".") {
            let dir = Self.fixturesDirectory.appendingPathComponent(folder)
            byFolder[folder] = try fm.contentsOfDirectory(atPath: dir.path)
                .filter { $0.hasSuffix(".json") }
                .map { dir.appendingPathComponent($0) }
        }
        return byFolder
    }

    func testEveryFolderIsAKnownFormatAndEveryFormatHasAFixture() throws {
        let found = try fixtures()
        XCTAssertEqual(Set(found.keys), Set(Self.formats.keys))
        for (folder, files) in found {
            XCTAssertFalse(files.isEmpty, "\(folder) has no fixtures")
        }
    }

    func testAConnectAnswerCarriesANewKeyOrNone() throws {
        let dir = Self.fixturesDirectory.appendingPathComponent("connect-response")
        let read = { (name: String) in
            try ContractCoding.decoder().decode(ConnectResponse.self,
                                                from: Data(contentsOf: dir.appendingPathComponent(name)))
        }
        XCTAssertNotNil(try read("new-key.json").linkKey)
        // One of the keys the device sent is the account's: it keeps it (#317).
        XCTAssertNil(try read("held-key.json").linkKey)
    }

    func testEveryFixtureDecodesAndEncodesBackToTheSameJSON() throws {
        for (folder, files) in try fixtures() {
            let roundTrip = try XCTUnwrap(Self.formats[folder], "unknown format \(folder)")
            for file in files {
                let original = try Data(contentsOf: file)
                do {
                    let encoded = try roundTrip(original)
                    XCTAssertEqual(try JSONTree(encoded), try JSONTree(original),
                                   "\(folder)/\(file.lastPathComponent) changed in a round trip")
                } catch {
                    XCTFail("\(folder)/\(file.lastPathComponent): \(error)")
                }
            }
        }
    }
}

/// A parsed JSON document, compared by value: 1 and 1.0 are equal.
struct JSONTree: Equatable {
    let value: JSONValue

    init(_ data: Data) throws {
        value = try JSONDecoder().decode(JSONValue.self, from: data)
    }

    static func == (lhs: JSONTree, rhs: JSONTree) -> Bool {
        normalized(lhs.value) == normalized(rhs.value)
    }

    private static func normalized(_ value: JSONValue) -> JSONValue {
        switch value {
        case .int(let int): return .double(Double(int))
        case .array(let items): return .array(items.map(normalized))
        case .object(let fields): return .object(fields.mapValues(normalized))
        default: return value
        }
    }
}
