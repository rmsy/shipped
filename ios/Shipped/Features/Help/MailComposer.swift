// MailComposer.swift
import MessageUI
import SwiftUI

/// Apple's mail sheet, filled in with a feedback message. Show it only
/// when `MFMailComposeViewController.canSendMail()` says yes.
struct MailComposer: UIViewControllerRepresentable {
    let message: FeedbackMessage
    /// Called once the sheet is done with: sent, saved, cancelled or
    /// failed.
    let finished: (MFMailComposeResult) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(finished: finished)
    }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let composer = MFMailComposeViewController()
        composer.mailComposeDelegate = context.coordinator
        composer.setToRecipients([message.to])
        composer.setSubject(message.subject)
        composer.setMessageBody(message.body, isHTML: false)
        return composer
    }

    func updateUIViewController(_ composer: MFMailComposeViewController, context: Context) {
        context.coordinator.finished = finished
    }

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        var finished: (MFMailComposeResult) -> Void

        init(finished: @escaping (MFMailComposeResult) -> Void) {
            self.finished = finished
        }

        func mailComposeController(_ controller: MFMailComposeViewController,
                                   didFinishWith result: MFMailComposeResult, error: Error?) {
            finished(result)
        }
    }
}
