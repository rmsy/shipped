// PKCETests.swift
import XCTest
@testable import SharedKit

final class PKCETests: XCTestCase {
    // MARK: - RFC 7636 Appendix B vector

    func testChallengeMatchesRFC7636AppendixBVector() {
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        let expected = "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
        XCTAssertEqual(PKCE.challenge(for: verifier), expected)
    }

    func testChallengeHasNoURLUnsafeCharacters() {
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        let challenge = PKCE.challenge(for: verifier)
        XCTAssertFalse(challenge.contains("+"))
        XCTAssertFalse(challenge.contains("/"))
        XCTAssertFalse(challenge.contains("="))
    }

    // MARK: - Verifier charset + length

    func testVerifierLengthsAndCharset() {
        let unreservedSet = CharacterSet(charactersIn:
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
        )
        for length in [43, 64, 128] {
            let verifier = PKCE.generateVerifier(length: length)
            XCTAssertEqual(verifier.count, length, "length \(length)")
            XCTAssertTrue(
                verifier.unicodeScalars.allSatisfy { unreservedSet.contains($0) },
                "non-unreserved char in verifier of length \(length): \(verifier)"
            )
        }
    }

    func testVerifierIsDistinctAcrossCalls() {
        let a = PKCE.generateVerifier()
        let b = PKCE.generateVerifier()
        XCTAssertNotEqual(a, b)
    }

    // MARK: - State

    func testRandomStateShape() {
        let state = PKCE.randomState()
        XCTAssertGreaterThan(state.count, 10)
        XCTAssertFalse(state.contains("+"))
        XCTAssertFalse(state.contains("/"))
        XCTAssertFalse(state.contains("="))
    }

    func testRandomStateIsDistinctAcrossCalls() {
        XCTAssertNotEqual(PKCE.randomState(), PKCE.randomState())
    }
}
