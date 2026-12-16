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

    var body: some View {
        let numbers = YouNumbers(model)
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("You", tableName: "You", comment: "Title of the You tab.")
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
        .navigationTitle(Text("You", tableName: "You", comment: "Title of the You tab."))
        .toolbar(.hidden, for: .navigationBar)
    }

    private func links(canShare: Bool) -> some View {
        ShippedList {
            if canShare {
                Button {
                    router.show(.share(.streak))
                } label: {
                    ValueRow(Text("Share your streak", tableName: "You", comment: "You: row that opens Share on the streak card."))
                }
                .buttonStyle(.plain)
            }
            Button {
                router.show(.settings)
            } label: {
                ValueRow(Text("Settings", tableName: "You", comment: "You: row that opens Settings."))
            }
            .buttonStyle(.plain)
        }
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
                value: Text(numbers.currentStreak, format: .number),
                label: Text("\(numbers.currentStreak) days in a row", tableName: "You",
                            comment: "You: under the current streak's number, which shows above it, so the number is left out."),
                isBrand: true
            )
            if let longest = numbers.longestStreak {
                YouStat(
                    value: Text(longest, format: .number),
                    label: Text("longest streak", tableName: "You", comment: "You: under the longest streak's number.")
                )
            }
            if let total = numbers.commitsThisYear {
                YouStat(
                    value: Text(total, format: .number),
                    label: Text("\(total) commits this year", tableName: "You",
                                comment: "You: under the number of commits this year, which shows above it, so the number is left out.")
                )
            }
            if let average = numbers.averagePerDay {
                YouStat(
                    value: Text(average, format: .number.precision(.fractionLength(1))),
                    label: Text("a day, on average", tableName: "You", comment: "You: under the average commits per day this year, as '4.2'.")
                )
            }
        }
    }
}

/// A big number with its label under it, read by VoiceOver as one.
private struct YouStat: View {
    let value: Text
    let label: Text
    var isBrand = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            value
                .shippedFont(.stat)
                .foregroundStyle(isBrand ? Color.brandText : Color.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            label
                .shippedFont(.detail)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("A year of history") { YouScreen().onFixture(.yearOfHistory) }
#Preview("First day") { YouScreen().onFixture(.firstDay) }
#endif
