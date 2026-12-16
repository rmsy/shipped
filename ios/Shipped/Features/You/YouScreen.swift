// YouScreen.swift
import SwiftUI
import SharedKit

/// The You tab: the current and longest streaks, commits this year and the
/// average per day, then the way into Share and Settings, as on the You
/// board. The board's "Your year in review" row is left out: Year in review
/// is not in v1.
struct YouScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    private let title = Text("You", tableName: "You", comment: "Title of the You tab.")

    var body: some View {
        let numbers = YouNumbers(model)
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    title
                        .shippedFont(.eyebrow)
                        .foregroundStyle(.textSecondary)
                        .accessibilityAddTraits(.isHeader)
                    if let numbers {
                        YouStats(numbers: numbers)
                            .padding(.top, Spacing.card)
                    }
                    Spacer(minLength: Spacing.xl)
                    links(canShare: numbers?.canShareStreak ?? false)
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.l)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
            }
        }
        .background(.canvas)
        .navigationTitle(title)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func links(canShare: Bool) -> some View {
        ShippedList {
            if canShare {
                link(Text("Share your streak", tableName: "You", comment: "You: row that opens Share on the streak card."),
                     to: .share(.streak))
            }
            link(Text("Settings", tableName: "You", comment: "You: row that opens Settings."), to: .settings)
        }
    }

    private func link(_ title: Text, to route: Route) -> some View {
        Button {
            router.show(route)
        } label: {
            ValueRow(title)
        }
        .buttonStyle(.plain)
    }
}

/// The numbers, two to a row, or one to a row at accessibility text sizes.
/// A number that can't be worked out yet is left out.
private struct YouStats: View {
    let numbers: YouNumbers

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: Spacing.m, alignment: .topLeading),
            count: dynamicTypeSize.isAccessibilitySize ? 1 : 2
        )
        LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.l) {
            YouStat(
                value: numbers.currentStreak.formatted(.number),
                label: Text("current streak", tableName: "You", comment: "You: under the current streak's number."),
                spoken: Text("Current streak: \(numbers.currentStreak) days", tableName: "You",
                             comment: "VoiceOver: the current streak on You."),
                isBrand: true
            )
            if let longest = numbers.longestStreak {
                YouStat(
                    value: longest.formatted(.number),
                    label: Text("longest streak", tableName: "You", comment: "You: under the longest streak's number."),
                    spoken: Text("Longest streak: \(longest) days", tableName: "You",
                                 comment: "VoiceOver: the longest streak on You.")
                )
            }
            if let total = numbers.commitsThisYear {
                YouStat(
                    value: total.formatted(.number),
                    label: Text("shipped this year", tableName: "You",
                                comment: "You: under the number of commits this year."),
                    spoken: Text("\(total) commits this year", tableName: "You",
                                 comment: "VoiceOver: the commits this year on You.")
                )
            }
            if let average = numbers.averagePerDay {
                let format = FloatingPointFormatStyle<Double>().precision(.fractionLength(1))
                YouStat(
                    value: average.formatted(format),
                    label: Text("a day, on average", tableName: "You",
                                comment: "You: under the average commits per day this year, as '4.2'."),
                    spoken: Text("\(average, format: format) commits a day, on average", tableName: "You",
                                 comment: "VoiceOver: the average commits per day this year on You, as '4.2'.")
                )
            }
        }
    }
}

/// A big number with its label under it. The label doesn't repeat the
/// number, so it can't agree with it; VoiceOver reads `spoken` instead,
/// which says both.
private struct YouStat: View {
    let value: String
    let label: Text
    let spoken: Text
    var isBrand = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            number
                .shippedFont(.stat)
                .foregroundStyle(isBrand ? Color.brandText : Color.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            label
                .shippedFont(.detail)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    /// The number with the stat's tight tracking between its digits but none
    /// after the last. Negative tracking after the last digit makes the text
    /// narrower than the digit, and at large sizes the digit is cut off.
    private var number: Text {
        guard let last = value.last else { return Text(verbatim: value) }
        return Text(verbatim: String(value.dropLast())) + Text(verbatim: String(last)).tracking(0)
    }
}

#if DEBUG
#Preview("A year of history") { YouScreen().onFixture(.yearOfHistory) }
#Preview("First day") { YouScreen().onFixture(.firstDay) }
#endif
