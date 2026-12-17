// HelpCopyPage.swift
import SwiftUI
import SharedKit

/// Shown in place of the mail sheet when the phone has no mail account, or
/// the mail sheet failed: the address and the details, each with a button
/// that copies it, to paste into any mail app. The details are shown as
/// they will be sent, in English, since support reads them.
struct HelpCopyPage: View {
    let message: FeedbackMessage

    @State private var copied: Copied?

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Copy and send", tableName: "Help",
                         comment: "Help: headline of the page that shows the support address and details to copy, when the phone has no mail account.")
                        .shippedFont(.headline)
                        .foregroundStyle(.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text("Paste them into any email.", tableName: "Help",
                         comment: "Help: the line under 'Copy and send', about the support address and details.")
                        .shippedFont(.lede)
                        .foregroundStyle(.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Spacing.s)
                    Text(verbatim: message.to)
                        .shippedFont(.title3)
                        .foregroundStyle(.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .padding(.top, Spacing.xl)
                        // A bare address fails the audit's readable-label
                        // check; VoiceOver says what it is first.
                        .accessibilityLabel(Text("Email \(message.to)", tableName: "Help",
                                                 comment: "Help: VoiceOver label for the support address on the copy page, as 'Email support@example.com'."))
                        .accessibilityIdentifier("help.copy.to")
                    ShippedCard {
                        Text(verbatim: message.copiedDetails)
                            .shippedFont(.detail)
                            .foregroundStyle(.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("help.copy.details.text")
                    }
                    .padding(.top, Spacing.m)
                    Spacer(minLength: Spacing.xl)
                    StackedButtons {
                        copyButton(.address, text: message.to)
                    } secondary: {
                        copyButton(.details, text: message.copiedDetails)
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(.canvas)
        .testMarker("help.copy")
    }

    private func copyButton(_ what: Copied, text: String) -> some View {
        Button {
            UIPasteboard.general.string = text
            copied = what
            AccessibilityNotification.Announcement(what.done).post()
        } label: {
            Text(copied == what ? what.done : what.title)
        }
        .accessibilityIdentifier(what.identifier)
    }
}

private enum Copied {
    case address, details

    var title: String {
        switch self {
        case .address: String(localized: "Copy address", table: "Help", comment: "Help: copies the support email address.")
        case .details: String(localized: "Copy details", table: "Help", comment: "Help: copies the details for a support email.")
        }
    }

    /// The button's title once it has copied, also announced to VoiceOver.
    var done: String {
        switch self {
        case .address: String(localized: "Address copied", table: "Help",
                              comment: "Help: the Copy address button after it copied.")
        case .details: String(localized: "Details copied", table: "Help",
                              comment: "Help: the Copy details button after it copied.")
        }
    }

    var identifier: String {
        switch self {
        case .address: "help.copy.address"
        case .details: "help.copy.details"
        }
    }
}

#if DEBUG
/// The copy page on the fixture's data, for the scene launcher.
struct HelpCopyScene: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HelpCopyPage(message: FeedbackMessage(kind: .feedback, snapshot: model.snapshot, context: .current))
    }
}

#Preview("Copy") { HelpCopyScene().onFixture(.threeOfFive) }
#endif
