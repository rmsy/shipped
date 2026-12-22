// ShareScreen.swift
import SwiftUI
import UIKit
import SharedKit

/// Share artwork for a streak, a day or a year, from the Share board. It
/// opens on the card for `subject`, lets the user switch between the cards
/// that have something to show, and hands the chosen one to the share sheet
/// as an image.
struct ShareScreen: View {
    let subject: ShareSubject

    @Environment(AppModel.self) private var model
    @Environment(\.calendar) private var calendar

    var body: some View {
        // Worked out here, once per change to the model; picking a card
        // only redraws `ShareContent`.
        ShareContent(subject: subject, facts: facts, timeZone: model.timeZone)
    }

    private var facts: ShareFacts {
        guard let day = model.todayInterval?.day, let counted = model.todayCount,
              let kind = model.todayKind else { return .none }
        return ShareFacts.make(
            subject: subject,
            days: model.days,
            today: Stats.Today(day: day, counted: counted, goal: model.goal),
            todayKind: kind,
            streak: model.streak ?? 0,
            firstWeekday: Weekday(calendarWeekday: calendar.firstWeekday) ?? .monday,
            settings: model.settings,
            timeZone: model.timeZone
        )
    }
}

private struct ShareContent: View {
    let subject: ShareSubject
    let facts: ShareFacts
    let timeZone: TimeZone

    @Environment(Router.self) private var router
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.displayScale) private var displayScale

    @State private var picked: ShareCard?
    @State private var drawn: Drawn?
    /// The height of everything that scrolls, the same in either order.
    @State private var contentHeight: CGFloat = 0

    /// A card drawn as the image Share sends, at the screen's scale: shown
    /// on screen, and the share sheet's preview.
    private struct Drawn {
        let export: ShareExport
        let image: UIImage
    }

    var body: some View {
        let cards = facts.cards
        let card = facts.card(preferring: picked ?? subject.card)
        let export = card.map { ShareExport(card: $0, facts: facts, timeZone: timeZone, locale: locale) }
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    Text("Share", tableName: "Share", comment: "Title of the Share screen.")
                        .shippedFont(.eyebrow)
                        .foregroundStyle(.textSecondary)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("share.title")
                    if let card {
                        // Two parts that change places, rather than two layouts
                        // to choose between, so each stays the same element as
                        // the text grows.
                        ForEach(parts(visibleHeight: proxy.size.height), id: \.self) { part in
                            switch part {
                            case .artwork: artwork
                            case .picker:
                                if cards.count > 1 {
                                    picker(cards, selected: card)
                                }
                            }
                        }
                    } else {
                        Text("Nothing to share yet.", tableName: "Share",
                             comment: "Share, when there is no streak and nothing shipped today or this year.")
                            .shippedFont(.lede)
                            .foregroundStyle(.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("share.empty")
                    }
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.top, Spacing.screen)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
        }
        // No gap of SwiftUI's own above the buttons, which would count as
        // space the picker can't use.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            buttons(export: export)
        }
        .background(.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task(id: export) {
            // The card at the screen's scale; the full-size image is drawn
            // only when the share sheet asks for it.
            guard let export else {
                drawn = nil
                return
            }
            // Until it is drawn, the last card drawn stays.
            guard let image = export.render(scale: displayScale) else { return }
            withShippedAnimation(Motion.fade) {
                drawn = Drawn(export: export, image: image)
            }
        }
    }

    // MARK: Parts

    private enum Part {
        case artwork, picker
    }

    /// The art above the picker, where both fit above the buttons. On a
    /// short phone, and at the accessibility text sizes, the place under the
    /// art is behind the buttons, so the picker goes first.
    private func parts(visibleHeight: CGFloat) -> [Part] {
        let pickerFirst = dynamicTypeSize.isAccessibilitySize || contentHeight > visibleHeight
        return pickerFirst ? [.picker, .artwork] : [.artwork, .picker]
    }

    /// The card as the image that is sent: a picture of a fixed size,
    /// whatever the text size, that VoiceOver reads as one image. Its
    /// place is kept while it is drawn.
    private var artwork: some View {
        ZStack {
            if let drawn {
                Image(uiImage: drawn.image)
                    .resizable()
                    .clipShape(RoundedRectangle(cornerRadius: Radius.artwork, style: .continuous))
                    .id(drawn.export.card)
                    .transition(.opacity)
                    .accessibilityLabel(drawn.export.spokenLabel)
                    .accessibilityIdentifier("share.artwork")
            }
        }
        .frame(width: ShareArtwork.size.width, height: ShareArtwork.size.height)
        .frame(maxWidth: .infinity)
    }

    /// The cards to pick from, as a row of tabs; stacked at the
    /// accessibility text sizes. One layout that changes shape, rather than
    /// two views to choose between, so each tab stays the same element as
    /// the text grows.
    private func picker(_ cards: [ShareCard], selected: ShareCard) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: Spacing.screen))
        return layout { tabs(cards, selected: selected) }
            .frame(maxWidth: .infinity)
    }

    private func tabs(_ cards: [ShareCard], selected: ShareCard) -> some View {
        ForEach(cards) { card in
            let isSelected = card == selected
            Button {
                withShippedAnimation(Motion.fade) { picked = card }
            } label: {
                tabTitle(card)
                    .shippedFont(.eyebrow)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, Spacing.xs)
                    .overlay(alignment: .bottom) {
                        // The underline marks the picked card without
                        // relying on colour.
                        if isSelected {
                            Rectangle()
                                .fill(.brandText)
                                .frame(height: Size.selectionRing)
                        }
                    }
                    .frame(minWidth: Size.minimumHitTarget, minHeight: Size.minimumHitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(isSelected ? .textPrimary : .textSecondary)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityIdentifier("share.card.\(card.rawValue)")
        }
    }

    private func tabTitle(_ card: ShareCard) -> Text {
        switch card {
        case .streak:
            return Text("Streak", tableName: "Share", comment: "Share: picks the streak art.")
        case .day:
            if let day = facts.day, !day.isToday {
                return Text(day.day.noon(in: timeZone),
                            format: Date.FormatStyle(timeZone: timeZone).month(.abbreviated).day())
            }
            return Text("Today", tableName: "Share", comment: "Share: picks the art for today.")
        case .year:
            return Text("Year", tableName: "Share", comment: "Share: picks the art for this year.")
        }
    }

    /// Share above Done, two equal buttons. With nothing to share, Done
    /// alone.
    private func buttons(export: ShareExport?) -> some View {
        StackedButtons {
            if let export {
                // The last card drawn is the sheet's picture, so a change
                // to the facts doesn't swap the link out while its sheet is
                // open. Before the first is drawn, the sheet has none.
                if let drawn {
                    shareLink(export, preview: SharePreview(shareTitle, image: Image(uiImage: drawn.image)))
                } else {
                    shareLink(export, preview: SharePreview(shareTitle))
                }
            }
        } secondary: {
            Button {
                router.dismiss()
            } label: {
                Text("Done", tableName: "Share", comment: "Share: closes the screen.")
            }
            .accessibilityIdentifier("share.done")
        }
        .padding(.horizontal, Spacing.screen)
        .padding(.vertical, Spacing.m)
        .background(.surface)
    }

    private func shareLink<Picture: Transferable>(_ export: ShareExport,
                                                   preview: SharePreview<Picture, Never>) -> some View {
        ShareLink(item: export, subject: shareMessage, message: shareMessage, preview: preview) {
            shareLabel
        }
        .accessibilityIdentifier("share.share")
    }

    private var shareTitle: Text {
        Text("Shipped", tableName: "Share", comment: "The app's name, at the foot of the share art.")
    }

    private var shareLabel: Text {
        Text("Share", tableName: "Share", comment: "Share: opens the share sheet with the art.")
    }

    /// The short text and the App Store link sent beside the image, once
    /// the listing exists (#54).
    private var shareMessage: Text? {
        ShareAppStore.link.map { link in
            Text("Made with Shipped \(link.absoluteString)", tableName: "Share",
                 comment: "Sent beside the share art. The argument is the App Store link.")
        }
    }
}

#if DEBUG
#Preview("Streak") { ShareScreen(subject: .streak).onFixture(.goalMet) }
#Preview("Today") {
    ShareScreen(subject: .day(FixtureCalendar(timeZone: .current).day(daysBeforeToday: 0))).onFixture(.goalMet)
}
#Preview("Nothing yet") { ShareScreen(subject: .streak).onFixture(.firstDay) }
#endif
