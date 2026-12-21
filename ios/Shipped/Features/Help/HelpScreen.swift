// HelpScreen.swift
import MessageUI
import SwiftUI
import SharedKit

/// Help and feedback, opened from Settings. Not drawn on the boards, so it
/// takes Settings' list: "Send feedback" opens a mail filled in with the
/// details support needs, "Support page" opens the support page, and
/// "Suggest a better translation" shows when the app isn't in English.
/// With no mail account on the phone, a page shows the address and the
/// details to copy instead.
struct HelpScreen: View {
    /// Whether the phone can send mail. Scenes and tests pass a fixed
    /// answer, since the simulator's depends on the machine.
    var canSendMail: () -> Bool = { MFMailComposeViewController.canSendMail() }
    /// The phone and app facts for the details, read from the system when
    /// a message is written; scenes and previews pass fixed ones.
    var context: FeedbackDetails.Context?

    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var composing: FeedbackMessage?
    @State private var copying: FeedbackMessage?
    /// A message the mail sheet failed to send, to show on the copy page
    /// once the sheet has closed.
    @State private var failed: FeedbackMessage?

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Help and feedback", tableName: "Help", comment: "Title of the Help and feedback screen.")
                        .shippedFont(.screenTitle)
                        .foregroundStyle(.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    rows
                        .padding(.top, Spacing.card)
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .edgeDemo()
        }
        .background(.canvas)
        .testMarker("help")
        .sheet(item: $composing, onDismiss: {
            // Pushed only once the sheet has gone: a push during its
            // dismissal can be dropped.
            copying = failed
            failed = nil
        }) { message in
            MailComposer(message: message) { result in
                if result == .failed { failed = message }
                composing = nil
            }
            .ignoresSafeArea()
            // Only Mail's own Cancel closes it, so a swipe never loses a
            // draft without Mail asking.
            .interactiveDismissDisabled()
        }
        .navigationDestination(item: $copying) { message in
            HelpCopyPage(message: message)
        }
    }

    private var rows: some View {
        ShippedList {
            row(Text("Send feedback", tableName: "Help", comment: "Help: the row that writes an email to support."),
                id: "feedback") { send(.feedback) }
            if let page = HelpLinks.supportPage {
                row(Text("Support page", tableName: "Help", comment: "Help: the row that opens the support web page."),
                    id: "support") { openURL(page) }
                    .accessibilityAddTraits(.isLink)
            }
            if !Self.isEnglish(context?.language ?? Bundle.main.preferredLocalizations.first ?? "en") {
                row(Text("Suggest a better translation", tableName: "Help",
                         comment: "Help: the row that writes an email suggesting a better translation. Shown only when the app isn't in English."),
                    id: "translation") { send(.translation) }
            }
        }
    }

    private func row(_ title: Text, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ValueRow(title)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("help.row.\(id)")
    }

    private func send(_ kind: FeedbackMessage.Kind) {
        let message = FeedbackMessage(kind: kind, snapshot: model.snapshot, context: context ?? .current)
        if canSendMail() {
            composing = message
        } else {
            copying = message
        }
    }

    /// Whether `language` ("en", "en-GB", "de") is English.
    nonisolated static func isEnglish(_ language: String) -> Bool {
        Locale.Language(identifier: language).languageCode == .english
    }
}

#if DEBUG
#Preview("English") { HelpScreen(canSendMail: { false }).onFixture(.threeOfFive) }
#Preview("German") { HelpScreen(canSendMail: { false }, context: .german).onFixture(.threeOfFive) }

extension FeedbackDetails.Context {
    /// The app shown in German, for scenes and previews of the translation
    /// row.
    static var german: Self {
        var context = current
        context.locale = "de_DE"
        context.language = "de"
        return context
    }
}
#endif
