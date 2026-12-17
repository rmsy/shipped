// NotificationPreview.swift
import SwiftUI
import SharedKit
import UIKit

/// One notification in step 11's preview.
struct PreviewNotice: Equatable, Identifiable {
    enum Kind: Equatable {
        /// The goal is met and the apps are open.
        case goalMet
        /// A commit counted, with the count it brought the day to.
        case counted(repo: String, count: Int)
        /// A streak reached a milestone.
        case streak(days: Int)
    }

    let kind: Kind
    /// How long before now it arrived.
    let age: TimeInterval

    var id: String { "\(kind)" }

    /// When it came, as a notification says it: "now", "1 hr. ago",
    /// "Yesterday", in the user's language.
    var ageText: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.dateTimeStyle = .named
        formatter.unitsStyle = .abbreviated
        formatter.formattingContext = .beginningOfSentence
        return formatter.localizedString(fromTimeInterval: -age)
    }

    /// What each choice puts on the Lock Screen, newest first, as the
    /// prototype shows it. Every commit: the goal met, and the commits
    /// before it that counted. Only big moments: the goal met, and
    /// yesterday's streak milestone. Never: nothing.
    static func notices(for choice: NotificationChoice, goal: Int) -> [PreviewNotice] {
        let goalMet = PreviewNotice(kind: .goalMet, age: 0)
        switch choice {
        case .everyCommit:
            // Sample repos: none are read before the app is set up.
            let counted = [(repo: "worker", back: 1), (repo: "shipped", back: 2)]
                .filter { goal - $0.back >= 1 }
                .map { PreviewNotice(kind: .counted(repo: $0.repo, count: goal - $0.back),
                                     age: TimeInterval(($0.back * 2 - 1) * 60 * 60)) }
            return [goalMet] + counted
        case .bigMoments:
            return [goalMet, PreviewNotice(kind: .streak(days: 30), age: 24 * 60 * 60)]
        case .never:
            return []
        }
    }
}

/// Step 11's preview of the Lock Screen: the notifications the chosen
/// option sends, drawn with the app's own icon.
struct NotificationPreview: View {
    let notices: [PreviewNotice]
    let goal: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Label {
                Text("Lock Screen", tableName: "OnboardingSetup",
                     comment: "Notifications step: above the preview of the notifications on the Lock Screen.")
            } icon: {
                Image(systemName: "lock.fill")
            }
            .shippedFont(.footnote)
            .foregroundStyle(.textSecondary)
            if notices.isEmpty {
                Text("Nothing on your Lock Screen.", tableName: "OnboardingSetup",
                     comment: "Notifications step: the preview when Never is chosen.")
                    .shippedFont(.rowValue)
                    .foregroundStyle(.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: Size.buttonHeight * 2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: Spacing.xs) {
                    ForEach(notices) { notice in
                        NoticeCard(notice: notice, goal: goal)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("setup.preview")
    }
}

/// A notification as iOS draws it on the Lock Screen: the app's icon, its
/// name, when it came, and the text.
private struct NoticeCard: View {
    let notice: PreviewNotice
    let goal: Int

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        HStack(alignment: .center, spacing: Spacing.s) {
            AppIconTile()
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                    Text("Shipped", tableName: "OnboardingSetup",
                         comment: "Notifications step, in the preview: the app's name on each notification, as iOS shows it.")
                        .shippedFont(.detail)
                        .foregroundStyle(.textPrimary)
                    Spacer(minLength: 0)
                    Text(verbatim: notice.ageText)
                        .shippedFont(.message)
                        .foregroundStyle(.textSecondary)
                }
                message
                    .shippedFont(.message)
                    .foregroundStyle(.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, Spacing.s)
        .padding(.horizontal, Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.surface, in: shape)
        .increasedContrastEdge(shape)
        .accessibilityElement(children: .combine)
    }

    private var message: Text {
        switch notice.kind {
        case .goalMet:
            return Text("Goal met. Your apps are open for the rest of the day.", tableName: "OnboardingSetup",
                        comment: "Notifications step, in the preview: the notification when the day's goal is met.")
        case .counted(let repo, let count):
            return Text("Your commit in \(repo) counted. \(count) of \(goal).", tableName: "OnboardingSetup",
                        comment: "Notifications step, in the preview: a commit that counted, with its repo and the day's count, as 'Your commit in worker counted. 4 of 5.'")
        case .streak(let days):
            return Text("\(days) days in a row. Seriously, this is a real accomplishment. Well done.",
                        tableName: "OnboardingSetup",
                        comment: "Notifications step, in the preview: a streak milestone, as '30 days in a row. …'")
        }
    }
}

/// The app's icon as the Home Screen shows it, small. If the bundle's icon
/// can't be read, the commit-grid mark on the brand orange stands in.
private struct AppIconTile: View {
    @ScaledMetric(relativeTo: .callout) private var side: CGFloat = 36

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: side * AppIconImage.cornerRatio, style: .continuous)
        Group {
            if let image = AppIconImage.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                GridMarkView(.onBrand)
                    .padding(side * 0.17)
                    .background(.brand)
            }
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .accessibilityHidden(true)
    }
}

/// The app's own icon, read from its bundle.
enum AppIconImage {
    /// An iOS icon's corner radius as a share of its side.
    static let cornerRatio: CGFloat = 0.2237

    @MainActor static let image: UIImage? = {
        guard let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any],
              let primary = icons["CFBundlePrimaryIcon"] as? [String: Any] else { return nil }
        if let name = primary["CFBundleIconName"] as? String, let image = UIImage(named: name) {
            return image
        }
        let files = primary["CFBundleIconFiles"] as? [String] ?? []
        return files.reversed().lazy.compactMap { UIImage(named: $0) }.first
    }()
}
