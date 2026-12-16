// ShareArtwork.swift
// The three cards of share art, drawn from the Share board, and the image
// Share hands to the share sheet.
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import SharedKit

/// One card of share art. It has its own colours, the same in light and
/// dark, and its own size: Dynamic Type doesn't change art that is saved as
/// an image. Share shows it as the image it sends (`ShareExport`), and
/// VoiceOver reads it as one image, by `spokenLabel`.
struct ShareArtwork: View {
    let card: ShareCard
    let facts: ShareFacts
    /// For the day card's date, as `AppModel.timeZone` gives it.
    let timeZone: TimeZone

    @Environment(\.locale) private var locale

    /// The board's card, 9:16 like a story on a social app.
    static let size = CGSize(width: 252, height: 448)
    /// The grid mark at the top of each card, from the board.
    static let markSide: CGFloat = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
            Text("Shipped", tableName: "Share", comment: "The app's name, at the foot of the share art.")
                .shippedFont(.footnote)
                .padding(.top, Spacing.screen)
        }
        .lineLimit(1)
        .padding(.vertical, Spacing.screen)
        .padding(.horizontal, Spacing.card)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .leading)
        .foregroundStyle(foreground)
        .background(background)
        .environment(\.colorScheme, colorScheme)
        .dynamicTypeSize(.large)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel(locale: locale))
        .accessibilityAddTraits(.isImage)
    }

    // MARK: VoiceOver

    /// What the card shows, in one line for VoiceOver: "Streak: 10 days in
    /// a row", "Today: 5 commits in 2 repos", "2026: 1,482 commits".
    func spokenLabel(locale: Locale) -> String {
        switch card {
        case .streak:
            return String(localized: "Streak: \(facts.streak) days in a row", table: "Share", locale: locale,
                          comment: "VoiceOver: the streak share art, read as one image.")
        case .day:
            guard let day = facts.day else { return "" }
            if !day.isToday {
                let when = day.day.noon(in: timeZone).formatted(Date.FormatStyle(locale: locale, timeZone: timeZone).weekday(.wide).month(.wide).day())
                return String(localized: "\(when): \(day.commits) commits in \(day.repos) repos", table: "Share",
                              locale: locale,
                              comment: "VoiceOver: the share art for a past day, read as one image. Args: the date, as 'Monday, December 14', commits, repos.")
            }
            return String(localized: "Today: \(day.commits) commits in \(day.repos) repos", table: "Share",
                          locale: locale,
                          comment: "VoiceOver: the share art for today, read as one image. Args: commits, repos.")
        case .year:
            guard let year = facts.year else { return "" }
            let name = year.year.formatted(.number.grouping(.never).locale(locale))
            return String(localized: "\(name): \(year.commits) commits", table: "Share", locale: locale,
                          comment: "VoiceOver: the year share art, read as one image. Args: the year, as '2026', commits.")
        }
    }

    // MARK: Colours

    /// Each card draws in a fixed appearance, so the art never changes
    /// with the phone's: the streak in orange, the day on black, the year
    /// on white.
    private var colorScheme: ColorScheme {
        card == .year ? .light : .dark
    }

    private var foreground: Color {
        card == .streak ? .onBrand : .textPrimary
    }

    private var background: Color {
        card == .streak ? .brand : .canvas
    }

    // MARK: Cards

    @ViewBuilder private var content: some View {
        switch card {
        case .streak: streak
        case .day: day
        case .year: year
        }
    }

    private var mark: some View {
        GridMarkView(foreground)
            .frame(width: Self.markSide, height: Self.markSide)
    }

    private var streak: some View {
        VStack(alignment: .leading, spacing: 0) {
            mark
            Spacer(minLength: Spacing.m)
            bigNumber(facts.streak, style: .display)
            line(Text("\(facts.streak) days in a row of shipping code.", tableName: "Share",
                      comment: "Streak share art, under the streak in huge type, which shows the number."))
        }
    }

    @ViewBuilder private var day: some View {
        if let day = facts.day {
            VStack(alignment: .leading, spacing: 0) {
                mark
                Text(day.day.noon(in: timeZone), format: dateStyle.weekday(.wide).month(.wide).day())
                    .shippedFont(.footnote)
                    .foregroundStyle(.textSecondary)
                    .minimumScaleFactor(0.6)
                    .padding(.top, Spacing.m)
                Spacer(minLength: Spacing.m)
                bigNumber(day.commits, style: .display)
                    .foregroundStyle(.brandText)
                line(day.isToday
                     ? Text("\(day.commits) commits in \(day.repos) repos today.", tableName: "Share",
                            comment: "Day share art for today, under the commits in huge type. Args: commits, repos.")
                     : Text("\(day.commits) commits in \(day.repos) repos.", tableName: "Share",
                            comment: "Day share art for a past day, under the commits in huge type. Args: commits, repos."))
            }
        }
    }

    @ViewBuilder private var year: some View {
        if let year = facts.year {
            VStack(alignment: .leading, spacing: 0) {
                mark
                Text(year.year, format: .number.grouping(.never))
                    .shippedFont(.footnote)
                    .padding(.top, Spacing.m)
                ShareYearGrid(cells: year.cells)
                    .padding(.top, Spacing.m)
                Spacer(minLength: Spacing.m)
                bigNumber(year.commits, style: .numeral)
                line(Text("\(year.commits) commits this year.", tableName: "Share",
                          comment: "Year share art, under the year's commits in large type, which shows the number."))
            }
        }
    }

    // MARK: Parts

    /// Dates in the model's time zone; the locale comes from the
    /// environment.
    private var dateStyle: Date.FormatStyle {
        Date.FormatStyle(timeZone: timeZone)
    }

    /// The huge number. A long one shrinks to fit the card's width.
    private func bigNumber(_ value: Int, style: ShippedTextStyle) -> some View {
        Text(value, format: .number)
            .shippedFont(style)
            .minimumScaleFactor(0.3)
    }

    /// The line under the number. A long translation wraps to three lines,
    /// then shrinks.
    private func line(_ text: Text) -> some View {
        text
            .shippedFont(.title3)
            .lineLimit(3)
            .minimumScaleFactor(0.5)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, Spacing.s)
    }
}

/// The year card's grid: one column a week, one cell a day, shaded by how
/// much was shipped, with History's cells and their marks for a day off, a
/// lapsed day and the goal met. Decorative: the number says what it shows.
private struct ShareYearGrid: View {
    let cells: [ShareFacts.Year.Cell]
    private let gap: CGFloat = 2

    var body: some View {
        let weeks = max(cells.count / 7, 1)
        let side = (ShareArtwork.size.width - 2 * Spacing.card - gap * CGFloat(weeks - 1)) / CGFloat(weeks)
        HStack(spacing: gap) {
            ForEach(0..<weeks, id: \.self) { week in
                VStack(spacing: gap) {
                    ForEach(0..<7, id: \.self) { weekday in
                        let index = week * 7 + weekday
                        HistoryCell(cells.indices.contains(index) ? cells[index] : .empty, side: side)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

extension HistoryCell {
    /// A day of the year art: its shade, its goal and its kind, never today
    /// or selected.
    init(_ cell: ShareFacts.Year.Cell, side: CGFloat) {
        self.init(level: cell.level, isGoalMet: cell.isGoalMet, kind: cell.kind, side: side)
    }
}

// MARK: - The image

/// A card as the share sheet sends it: a PNG, 1080 by 1920 pixels, drawn
/// only when the sheet asks for it.
struct ShareExport: Transferable, Equatable, Sendable {
    let card: ShareCard
    let facts: ShareFacts
    let timeZone: TimeZone
    let locale: Locale

    /// 1080 pixels wide: a story's full width, and sharp in Messages.
    static let pixelWidth: CGFloat = 1080

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { try await $0.png() }
            .suggestedFileName("Shipped.png")
    }

    struct RenderFailed: Error {}

    /// Draws the card at full size, then encodes it off the main thread.
    func png() async throws -> Data {
        let image = await render(scale: Self.pixelWidth / ShareArtwork.size.width)
        guard let png = image?.pngData() else { throw RenderFailed() }
        return png
    }

    /// The card as an image at `scale`: small for the sheet's preview, full
    /// size to send.
    @MainActor
    func render(scale: CGFloat) -> UIImage? {
        let artwork = ShareArtwork(card: card, facts: facts, timeZone: timeZone)
            .environment(\.locale, locale)
        let renderer = ImageRenderer(content: artwork)
        renderer.scale = scale
        renderer.isOpaque = true
        return renderer.uiImage
    }
}

/// Where the App Store listing is, to send beside the image. Empty until
/// the listing exists (#54).
enum ShareAppStore {
    static let link: URL? = nil
}
