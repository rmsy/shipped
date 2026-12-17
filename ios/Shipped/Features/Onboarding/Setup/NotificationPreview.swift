// NotificationPreview.swift
import SwiftUI
import SharedKit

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
    /// "yesterday", in the user's language.
    @MainActor var ageText: String {
        Self.ageFormatter.localizedString(fromTimeInterval: -age)
    }

    @MainActor private static let ageFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.dateTimeStyle = .named
        formatter.unitsStyle = .abbreviated
        formatter.formattingContext = .standalone
        return formatter
    }()

    /// What each choice puts on the Lock Screen, newest first, as the
    /// prototype shows it. Every commit: the goal met, and the commits
    /// before it that counted. Only big moments: the goal met, and
    /// yesterday's streak milestone. Never: nothing.
    static func notices(for choice: NotificationChoice, goal: Int) -> [PreviewNotice] {
        let goalMet = PreviewNotice(kind: .goalMet, age: 0)
        switch choice {
        case .everyCommit:
            // Sample repos: none are read before the app is set up. The
            // commits before the one that met the goal, as many as it has.
            let counted = [
                PreviewNotice(kind: .counted(repo: "worker", count: goal - 1), age: 60 * 60),
                PreviewNotice(kind: .counted(repo: "shipped", count: goal - 2), age: 3 * 60 * 60),
            ]
            return [goalMet] + counted.prefix(max(0, goal - 1))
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
    let choice: NotificationChoice
    let goal: Int

    var body: some View {
        let notices = PreviewNotice.notices(for: choice, goal: goal)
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

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        Group {
            // At accessibility sizes each part takes the card's full width,
            // so no word has to break.
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    AppIconTile()
                    name
                    age
                    text
                }
            } else {
                HStack(alignment: .center, spacing: Spacing.s) {
                    AppIconTile()
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                            name
                            Spacer(minLength: 0)
                            age
                        }
                        text
                    }
                }
            }
        }
        .padding(.vertical, Spacing.s)
        .padding(.horizontal, Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.surface, in: shape)
        .increasedContrastEdge(shape)
        .accessibilityElement(children: .combine)
    }

    private var name: some View {
        Text("Shipped", tableName: "OnboardingSetup",
             comment: "Notifications step, in the preview: the app's name on each notification, as iOS shows it.")
            .shippedFont(.detail)
            .foregroundStyle(.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var age: some View {
        Text(verbatim: notice.ageText)
            .shippedFont(.message)
            .foregroundStyle(.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var text: some View {
        message
            .shippedFont(.message)
            .foregroundStyle(.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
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

/// The app's icon, small: the commit-grid mark on the brand orange, as the
/// shield's tile draws it. Drawn rather than read from the bundle: reading
/// the Icon Composer icon with `UIImage(named:)` stopped the scene render
/// tests with "Need an imageRef".
private struct AppIconTile: View {
    @ScaledMetric(relativeTo: .callout) private var scaledSide: CGFloat = 36
    /// It grows with the text, to this at most: at the largest sizes it
    /// would otherwise crowd the words out.
    private static let largestSide: CGFloat = 56

    var body: some View {
        let side = min(scaledSide, Self.largestSide)
        let scale = side / GridMark.tileSide
        RoundedRectangle(cornerRadius: GridMark.tileCornerRadius * scale, style: .continuous)
            .fill(.brand)
            .overlay {
                GridMark()
                    .fill(Color.onBrand)
                    .frame(width: GridMark.tileMarkSide * scale, height: GridMark.tileMarkSide * scale)
            }
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }
}
