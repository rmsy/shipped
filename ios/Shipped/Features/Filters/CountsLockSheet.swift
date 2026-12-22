// CountsLockSheet.swift
import SwiftUI
import SharedKit

/// Asks before a change that locks apps again, from its board: what today
/// drops to and how many more commits unlock, a button that names the
/// change, and Cancel, which changes nothing.
struct CountsLockSheet: View {
    let ask: CountsEditor.Ask
    let confirm: () -> Void
    let cancel: () -> Void

    /// The sheet is as tall as its content, up to the whole screen, where it
    /// scrolls.
    @State private var height: CGFloat = 320

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                CountsText.lockTitle
                    .shippedFont(.title)
                    .foregroundStyle(.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                CountsText.lockMessage(ask.drop)
                    .shippedFont(.lede)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Spacing.s)
                    .accessibilityIdentifier("whatCounts.lock.message")
                StackedButtons {
                    Button(action: confirm) { CountsText.confirm(ask.change) }
                        .accessibilityIdentifier("whatCounts.lock.confirm")
                } secondary: {
                    Button(action: cancel) { CountsText.cancel }
                        .accessibilityIdentifier("whatCounts.lock.cancel")
                }
                .padding(.top, Spacing.xl)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.xl)
            .padding(.bottom, Spacing.m)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(.canvas)
        .presentationDetents([.height(height)])
        .testMarker("whatCounts.lock")
    }
}
