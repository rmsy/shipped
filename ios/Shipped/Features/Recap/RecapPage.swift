// RecapPage.swift
import SwiftUI
import SharedKit

/// The Recap board: the day's commits stream up the screen as the count
/// climbs to the total, then "Well done." A tap skips to "Well done.".
///
/// Under Reduce Motion nothing streams: the lines stand still, then cross
/// fade to "Well done.". With VoiceOver running the lines stay until the
/// user moves on, so they can be read.
struct RecapPage: View {
    let content: RecapContent
    @Binding var finished: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var streaming = false
    @State private var linesHeight: CGFloat = 0

    private var animates: Bool { !reduceMotion && !voiceOver }

    var body: some View {
        Group {
            if finished {
                wellDone.shippedTransition(.rise)
            } else {
                commits.transition(.opacity)
            }
        }
        .task(id: finished) { await play() }
    }

    // MARK: The commits

    private var commits: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            CountUp(total: content.total, animates: animates)
            if animates {
                GeometryReader { proxy in
                    lines
                        .fixedSize(horizontal: false, vertical: true)
                        .offset(y: streaming ? -linesHeight : proxy.size.height)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                            linesHeight = height
                            startStreaming()
                        }
                }
                .clipped()
                .mask(edgeFade)
                .accessibilityHidden(true)
            } else {
                ScrollView {
                    lines
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding(.top, Spacing.l)
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            ForEach(content.lines) { line in
                RecapLineView(line: line)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Lines fade in at the bottom and out at the top, as on the board.
    private var edgeFade: some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0),
                .init(color: .textPrimary, location: 0.22),
                .init(color: .textPrimary, location: 0.78),
                .init(color: .clear, location: 1),
            ],
            startPoint: .top, endPoint: .bottom
        )
    }

    // MARK: Well done

    private var wellDone: some View {
        RecapPageFrame(alignment: .center) {
            Text("Well done.", tableName: "Recap", comment: "The recap's headline, once the commits have played.")
                .shippedFont(.headline)
                .accessibilityAddTraits(.isHeader)
            endLine
                .shippedFont(.lede)
                .foregroundStyle(.textSecondary)
                .padding(.top, Spacing.m)
        }
        .multilineTextAlignment(.center)
    }

    private var endLine: Text {
        let total = Text("\(content.total) commits today.", tableName: "Recap",
                         comment: "Under 'Well done.': today's count.")
        guard let until = content.appsOpenUntil else { return total }
        let open = Text("Your apps are open until \(until, format: .dateTime.hour().minute()).", tableName: "Recap",
                        comment: "Under 'Well done.', after the count: when the day ends and the apps lock again.")
        return Text("\(total) \(open)", tableName: "Recap",
                    comment: "Under 'Well done.': the count, then when the apps lock again, as two sentences.")
    }

    // MARK: Playing

    /// Moves on to "Well done." once the lines have streamed past. With
    /// VoiceOver it waits for the user.
    private func play() async {
        guard !finished, !voiceOver else { return }
        try? await Task.sleep(for: .seconds(Motion.streamDuration))
        finish()
    }

    /// Starts the lines moving once they have been measured, so they
    /// stream all the way past.
    private func startStreaming() {
        guard animates, !streaming, linesHeight > 0 else { return }
        withShippedAnimation(Motion.stream, reduceMotion: reduceMotion) { streaming = true }
    }

    private func finish() {
        guard !Task.isCancelled, !finished else { return }
        withShippedAnimation(Motion.fade, reduceMotion: reduceMotion) { finished = true }
    }
}

/// The recap's count, climbing to the total as the lines stream: slowly,
/// then fast, landing a little before the lines finish, as on the board.
/// Its own view, so each step redraws only the count.
struct CountUp: View {
    let total: Int
    let animates: Bool

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var shown = 0

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            Self.number(shown, locale: locale)
                .padding(.trailing, statTracking)
            CommitsUnit(count: shown)
                .shippedFont(.emphasis)
                .foregroundStyle(.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(total) commits today", tableName: "Recap",
                                 comment: "VoiceOver: the recap's count."))
        .task { await count() }
    }

    /// The count, its last digit whole.
    static func number(_ value: Int, locale: Locale) -> some View {
        Text(trackedNumber: value.formatted(.number.locale(locale)))
            .shippedFont(.stat)
            .monospacedDigit()
            .foregroundStyle(.brandText)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
    }

    /// `stat`'s tracking at this text size (negative). The count no longer
    /// has it after its last digit, so that digit isn't cut off; as the
    /// count's trailing padding it pulls what follows back to where it was.
    private var statTracking: CGFloat {
        let style = ShippedTextStyle.stat
        return style.tracking(at: style.pointSize(at: UIContentSizeCategory(dynamicTypeSize)))
    }

    private func count() async {
        guard animates else {
            shown = total
            return
        }
        let clock = ContinuousClock()
        let start = clock.now
        let duration = Duration.seconds(Motion.streamDuration * 0.92)
        while !Task.isCancelled {
            let progress = min(1, (clock.now - start) / duration)
            let next = Int((Double(total) * progress * progress).rounded())
            if next != shown { shown = next }
            if progress >= 1 { break }
            try? await Task.sleep(for: .milliseconds(40))
        }
    }
}

/// One line of the recap: the repo small above, the message large. Sizes,
/// indents and strengths vary from line to line, as on the board, but the
/// same line always looks the same.
private struct RecapLineView: View {
    let line: RecapLine

    private static let styles: [ShippedTextStyle] = [.title3, .emphasis, .title2, .emphasis, .title]
    private static let indents: [CGFloat] = [0, Spacing.xl, Spacing.s, Spacing.l, Spacing.xs]

    var body: some View {
        // A fixed scramble of the line's position, so neighbours differ.
        let pick = line.id * 7 + 3
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            if let label {
                label
                    .shippedFont(.caption)
                    .foregroundStyle(.textSecondary)
            }
            main
                .shippedFont(Self.styles[pick % Self.styles.count])
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, Self.indents[pick % Self.indents.count])
        .accessibilityElement(children: .combine)
    }

    private var label: Text? {
        switch line.kind {
        case .commit(let repo, let message):
            return message == nil ? nil : Text(verbatim: repo)
        case .more(let repo, _):
            return Text(verbatim: repo)
        case .otherRepos(let repos, _):
            return Text("\(repos) other repos", tableName: "Recap",
                        comment: "Recap line's small label, for repos past the ones it names.")
        }
    }

    private var main: Text {
        switch line.kind {
        case .commit(let repo, let message):
            return Text(verbatim: message ?? repo)
        case .more(_, let commits):
            return Text("\(commits) more commits", tableName: "Recap",
                        comment: "Recap line: the rest of a repo's commits, under the repo's name.")
        case .otherRepos(_, let commits):
            return Text("\(commits) commits", tableName: "Recap",
                        comment: "Recap line: the commits in repos past the ones it names.")
        }
    }
}
