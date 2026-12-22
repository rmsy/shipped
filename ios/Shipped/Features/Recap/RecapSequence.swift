// RecapSequence.swift
import SwiftUI
import SharedKit

/// The recap and the pages after the goal, one at a time, from the Recap
/// and After the goal boards. A tap anywhere skips to the next page; the
/// last page offers Share and Done; the close button, or the escape
/// gesture in VoiceOver, closes the whole sequence, and closing it may ask
/// for an App Store rating (`ReviewPrompt`).
struct RecapSequence: View {
    enum Page: Equatable {
        case recap
        case after(AfterPage)
    }

    /// Where the sequence is: the page, and on the recap whether it has
    /// reached "Well done.".
    private struct PageTurn: Equatable {
        let index: Int
        let recapFinished: Bool
    }

    let content: RecapContent
    let pages: [Page]

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var index = 0
    /// Whether the recap page has reached "Well done.".
    @State private var recapFinished = false

    /// The whole sequence, the recap first.
    init(content: RecapContent, includesRecap: Bool = true) {
        self.content = content
        let after = content.pages.map(Page.after)
        // With nothing to show after the goal, the recap stands alone.
        pages = includesRecap || after.isEmpty ? [.recap] + after : after
    }

    /// The page showing. Clamped, as a commit that lands while the
    /// sequence is open rebuilds it.
    private var current: Int { min(index, pages.count - 1) }

    var body: some View {
        let page = pages[current]
        let look = look(at: current)
        VStack(spacing: 0) {
            topBar
            pageView(page)
                .id(current)
                .shippedTransition(.rise)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            // With VoiceOver the recap waits, so its button shows at once.
            if page != .recap || recapFinished || voiceOver {
                buttons(look: look)
                    .padding(.bottom, Spacing.m)
                    .shippedTransition(.rise)
            }
        }
        .padding(.horizontal, Spacing.screen)
        .foregroundStyle(look.foreground)
        .background(look.background.ignoresSafeArea())
        .environment(\.colorScheme, look.scheme)
        // Dark type on the orange, unlike its content's scheme.
        .statusBar(on: look == .dark ? .dark : .light)
        .environment(\.recapPageLook, look)
        .shippedAnimation(Motion.colorChange, value: current)
        // VoiceOver stays on the button that turned the page.
        .announces(RecapWords.words(for: page, content: content, recapFinished: recapFinished),
                   trigger: PageTurn(index: current, recapFinished: recapFinished))
        .contentShape(Rectangle())
        .onTapGesture(perform: advance)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, close)
        .toolbar(.hidden, for: .navigationBar)
    }

    // MARK: Parts

    private var topBar: some View {
        HStack(spacing: Spacing.m) {
            if pages.count > 1 {
                ProgressPips(count: pages.count, current: current)
            } else {
                Spacer()
            }
            Button(action: close) {
                Image(systemName: "xmark")
                    .shippedFont(.emphasis)
                    .frame(minWidth: Size.minimumHitTarget, minHeight: Size.minimumHitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Close", tableName: "Recap", comment: "VoiceOver: closes the recap."))
            .accessibilityIdentifier("recap.close")
        }
    }

    @ViewBuilder private func pageView(_ page: Page) -> some View {
        switch page {
        case .recap:
            RecapPage(content: content, finished: $recapFinished)
        case .after(.streak(let streak)):
            StreakPageView(page: streak)
        case .after(.finish(let finish)):
            FinishPageView(page: finish)
        case .after(.week(let week)):
            WeekPageView(page: week)
        case .after(.milestone(let milestone)):
            MilestonePageView(page: milestone)
        }
    }

    @ViewBuilder private func buttons(look: PageLook) -> some View {
        if current < pages.count - 1 {
            Button(action: advance) {
                Text("Continue", tableName: "Recap", comment: "Button: the next page of the recap.")
            }
            .buttonStyle(look.primaryButton)
            .accessibilityIdentifier("recap.continue")
        } else {
            VStack(spacing: Spacing.s) {
                Button(action: share) {
                    Text("Share", tableName: "Recap", comment: "Button on the recap's last page: opens Share.")
                }
                .buttonStyle(look.primaryButton)
                .accessibilityIdentifier("recap.share")
                Button(action: close) {
                    Text("Done", tableName: "Recap", comment: "Button on the recap's last page: closes it.")
                }
                .buttonStyle(look.secondaryButton)
                .accessibilityIdentifier("recap.done")
            }
        }
    }

    /// The board's colours, in turn: the recap is dark, then orange, dark,
    /// light and dark again after the goal.
    private func look(at index: Int) -> PageLook {
        guard pages[index] != .recap else { return .dark }
        let afterIndex = index - (pages.first == .recap ? 1 : 0)
        return [PageLook.brand, .dark, .light, .dark][afterIndex % 4]
    }

    // MARK: Actions

    private func advance() {
        withShippedAnimation(Motion.rise, reduceMotion: reduceMotion) {
            if pages[current] == .recap, !recapFinished {
                recapFinished = true
            } else if current < pages.count - 1 {
                index = current + 1
            }
        }
    }

    private func share() {
        router.show(.share(content.day.map(ShareSubject.day) ?? .streak))
    }

    private func close() {
        router.dismiss()
        model.askForReviewIfDue()
    }
}

/// A page's colours. The recap and the pages after it look the same in
/// light and dark mode, as on the boards: each page sets its own scheme.
enum PageLook {
    /// Black type on orange.
    case brand
    /// White on black.
    case dark
    /// Black on white.
    case light

    var scheme: ColorScheme {
        self == .light ? .light : .dark
    }

    var background: Color {
        self == .brand ? .brand : .canvas
    }

    var foreground: Color {
        self == .brand ? .onBrand : .textPrimary
    }

    var secondary: Color {
        self == .brand ? .onBrandSecondary : .textSecondary
    }

    var primaryButton: ShippedButtonStyle {
        self == .brand ? .shippedOnBrand : .shippedPrimary
    }

    var secondaryButton: ShippedButtonStyle {
        self == .brand ? .shippedPrimary : .shippedSecondary
    }
}

extension EnvironmentValues {
    /// The look of the recap page being drawn, for its secondary text.
    @Entry var recapPageLook: PageLook = .dark
}

/// The bars at the top of the After the goal board: one per page, filled
/// up to the current one.
private struct ProgressPips: View {
    let count: Int
    let current: Int

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: Spacing.xs) {
            ForEach(0..<count, id: \.self) { page in
                Capsule()
                    .frame(height: Spacing.xxs)
                    .opacity(page <= current ? 1 : (contrast == .increased ? 0.45 : 0.25))
            }
        }
        // As tall as a hit target, so the element VoiceOver lands on is
        // big enough to find.
        .frame(maxWidth: .infinity, minHeight: Size.minimumHitTarget)
        .contentShape(Rectangle())
        .shippedAnimation(Motion.fade, value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Page \(current + 1) of \(count)", tableName: "Recap",
                                 comment: "VoiceOver: where the recap is, as 'Page 2 of 4'."))
    }
}
