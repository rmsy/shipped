// Identifiers.swift
import Foundation

/// GitHub's numeric user ID. Usernames can change; this never does.
public typealias GitHubUserID = Int

/// One form of commit ID everywhere (the push, the Worker's log and the
/// device's day records), so duplicates compare exactly: the first 12 hex
/// characters of the commit's SHA, lower case.
public struct CommitID: RawRepresentable, Codable, Hashable, Comparable, Sendable, CustomStringConvertible {
    public static let length = 12

    public let rawValue: String

    public init?(rawValue: String) {
        guard rawValue.count == Self.length,
              rawValue.allSatisfy({ $0.isHexDigit && !$0.isUppercase }) else {
            return nil
        }
        self.rawValue = rawValue
    }

    /// The commit ID for a full SHA as GitHub gives it.
    public init?(sha: String) {
        guard sha.count >= Self.length else { return nil }
        self.init(rawValue: String(sha.prefix(Self.length)).lowercased())
    }

    public var description: String { rawValue }

    public static func < (lhs: CommitID, rhs: CommitID) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// A day of Shipped's calendar, named by the date it starts on: the day
/// "2026-12-15" runs from the day end on December 15 to the day end on
/// December 16, in the phone's time zone at the time.
public struct DayKey: RawRepresentable, Codable, Hashable, Comparable, Sendable, CustomStringConvertible {
    public let rawValue: String
    public let year: Int
    public let month: Int
    public let day: Int

    public init?(year: Int, month: Int, day: Int) {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        guard (1...9999).contains(year), components.isValidDate(in: Self.gregorian) else {
            return nil
        }
        self.year = year
        self.month = month
        self.day = day
        func padded(_ value: Int, _ width: Int) -> String {
            let digits = String(value)
            return String(repeating: "0", count: max(0, width - digits.count)) + digits
        }
        self.rawValue = "\(padded(year, 4))-\(padded(month, 2))-\(padded(day, 2))"
    }

    /// "YYYY-MM-DD".
    public init?(rawValue: String) {
        let parts = rawValue.split(separator: "-", omittingEmptySubsequences: false)
        guard rawValue.count == 10, parts.count == 3,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else {
            return nil
        }
        self.init(year: year, month: month, day: day)
        guard self.rawValue == rawValue else { return nil }
    }

    public var description: String { rawValue }

    private static let gregorian = Calendar(identifier: .gregorian)

    public static func < (lhs: DayKey, rhs: DayKey) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// A link key: 256 random bits from the Worker, base64url without padding.
/// It lets any of the user's devices use a linked account without a GitHub
/// token, and lives in iCloud Keychain.
public struct LinkKey: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String

    public init?(rawValue: String) {
        guard rawValue.utf8.count == 43, rawValue.utf8.allSatisfy(Self.isBase64URL) else { return nil }
        self.rawValue = rawValue
    }

    private static func isBase64URL(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"),
             UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "_"):
            return true
        default:
            return false
        }
    }
}

/// Coding for the string-backed identifiers: a JSON string, refused when it
/// breaks the identifier's rule.
public protocol ValidatedString: RawRepresentable, Codable where RawValue == String {}

extension ValidatedString {
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let value = Self(rawValue: raw) else {
            throw DecodingError.invalid("invalid \(Self.self): \(raw)", in: decoder)
        }
        self = value
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

extension CommitID: ValidatedString {}
extension DayKey: ValidatedString {}
extension LinkKey: ValidatedString {}
