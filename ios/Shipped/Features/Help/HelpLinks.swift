// HelpLinks.swift
import Foundation
import SharedKit

/// Where help goes. Placeholders until the domain, the support page and
/// the support address exist (#42), which replaces both values here.
enum HelpLinks {
    /// The support email address. A placeholder: mail sent to it goes
    /// nowhere.
    static let supportAddress = "support@example.com"

    /// The support page. A placeholder: production's landing page, in
    /// every build.
    static let supportPage: URL? = BackendEnvironment.production.workerURL
}
