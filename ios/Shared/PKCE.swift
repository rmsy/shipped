// PKCE.swift
import Foundation
import CryptoKit
import Security

public enum PKCE {
    /// RFC 7636 unreserved set: ALPHA / DIGIT / "-" / "." / "_" / "~"
    static let unreserved: [Character] = Array(
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    /// Random verifier of `length` chars from the RFC 7636 unreserved set.
    /// `length` must be in 43...128 (RFC); defaults to 64.
    public static func generateVerifier(length: Int = 64) -> String {
        precondition((43...128).contains(length))
        var bytes = [UInt8](repeating: 0, count: length)
        let s = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        precondition(s == errSecSuccess)
        return String(bytes.map { unreserved[Int($0) % unreserved.count] })
    }

    /// BASE64URL(SHA256(verifier)), no padding.
    public static func challenge(for verifier: String) -> String {
        let h = SHA256.hash(data: Data(verifier.utf8))
        return base64URL(Data(h))
    }

    /// 16 random bytes as base64url, no padding — for OAuth `state`.
    public static func randomState(byteCount: Int = 16) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        let s = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        precondition(s == errSecSuccess)
        return base64URL(Data(bytes))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
