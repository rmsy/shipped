// FeedbackMessage.swift
import Foundation

/// An email to support: feedback, or a better translation. The body leaves
/// room to write at the top and ends with the details.
struct FeedbackMessage: Equatable, Hashable, Identifiable, Sendable {
    enum Kind: String, Sendable {
        case feedback
        case translation
    }

    let kind: Kind
    let to: String
    let subject: String
    let details: String

    var id: Self { self }

    /// "Shipped feedback", or "Shipped translation (de_DE)" with the
    /// locale, so a suggestion says which translation it is about.
    init(kind: Kind, details: FeedbackDetails, locale: String, to: String = HelpLinks.supportAddress) {
        self.kind = kind
        self.to = to
        self.details = details.text
        switch kind {
        case .feedback:
            subject = String(localized: "Shipped feedback", table: "Help",
                             comment: "Help: the subject of a feedback email.")
        case .translation:
            subject = String(localized: "Shipped translation (\(locale))", table: "Help",
                             comment: "Help: the subject of an email suggesting a better translation, with the locale, as 'Shipped translation (de_DE)'.")
        }
    }

    /// A message about the phone and settings in `snapshot`, in the
    /// locale of `context`.
    init(kind: Kind, snapshot: AppSnapshot, context: FeedbackDetails.Context) {
        self.init(kind: kind, details: FeedbackDetails(snapshot: snapshot, context: context), locale: context.locale)
    }

    /// Room to write, then the details under a rule.
    var body: String {
        "\n\n\n--\n" + details
    }

    /// What "Copy details" copies when there is no mail account: the
    /// subject, so a pasted message still says what it is about, then the
    /// details.
    var copiedDetails: String {
        subject + "\n\n" + details
    }
}
