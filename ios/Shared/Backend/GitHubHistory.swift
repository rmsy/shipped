// GitHubHistory.swift
import Foundation

/// Reads from GitHub with this device's token: the 28 days before setup,
/// gaps the Worker's log cannot fill, and the repo list for the filters.
///
/// A stub until #103.
public enum GitHubHistory {
    public static let ticket = 103

    public static func repoCatalog(token: String) async throws -> RepoCatalog {
        throw NotImplemented("GitHubHistory.repoCatalog", ticket: ticket)
    }
}
