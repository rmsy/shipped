// CountsPage.swift
import SwiftUI
import SharedKit

/// The frame every What counts page shares, from its boards: a title with a
/// line under it, the page's content, and what sits at the bottom. It shows
/// the sheet that asks before a change that locks apps again, and the line
/// that says a change couldn't be saved.
struct CountsPage<Content: View, Footer: View>: View {
    /// What the page belongs to, over its title ("Repos").
    var eyebrow: Text?
    let title: Text
    var titleStyle: ShippedTextStyle = .screenTitle
    var lede: Text?
    /// The page's name, for UI tests: "whatCounts.repos".
    let marker: String
    let editor: CountsEditor
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer

    @Environment(AppModel.self) private var model

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let eyebrow {
                        eyebrow
                            .shippedFont(.eyebrow)
                            .foregroundStyle(.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, Spacing.m)
                    }
                    title
                        .shippedFont(titleStyle)
                        .foregroundStyle(.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let lede {
                        lede
                            .shippedFont(.lede)
                            .foregroundStyle(.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, Spacing.s)
                            .accessibilityIdentifier("\(marker).lede")
                    }
                    if editor.saveFailed {
                        CountsNotice(CountsText.saveFailed)
                            .padding(.top, Spacing.m)
                            .accessibilityIdentifier("whatCounts.saveFailed")
                            .transition(.opacity)
                    }
                    content
                        .padding(.top, Spacing.card)
                    Spacer(minLength: Spacing.xl)
                    footer
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(.canvas)
        .shippedAnimation(Motion.fade, value: editor.saveFailed)
        .sheet(item: Binding(get: { editor.ask }, set: { if $0 == nil { editor.cancel() } }),
               onDismiss: { editor.sheetClosed() }) { ask in
            CountsLockSheet(ask: ask) {
                editor.confirm(in: model)
            } cancel: {
                editor.cancel()
            }
        }
        .testMarker(marker)
    }
}

extension CountsPage where Footer == EmptyView {
    init(eyebrow: Text? = nil, title: Text, lede: Text? = nil, marker: String, editor: CountsEditor,
         @ViewBuilder content: () -> Content) {
        self.init(eyebrow: eyebrow, title: title, lede: lede, marker: marker, editor: editor,
                  content: content, footer: { EmptyView() })
    }
}

/// A line that says something didn't work. VoiceOver moves to it as it
/// shows.
struct CountsNotice: View {
    private let message: Text
    @AccessibilityFocusState private var isFocused: Bool

    init(_ message: Text) {
        self.message = message
    }

    var body: some View {
        message
            .shippedFont(.message)
            .foregroundStyle(.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityFocused($isFocused)
            .onAppear { isFocused = true }
    }
}

/// A switch with a small detail beside its name ("api  2 today"), which goes
/// under the name at accessibility text sizes.
struct CountsToggle: View {
    let title: Text
    var detail: Text?
    @Binding var isOn: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.s))
        Toggle(isOn: $isOn) {
            layout {
                title
                    .shippedFont(.rowLabel)
                    .foregroundStyle(.textPrimary)
                if let detail {
                    detail
                        .shippedFont(.footnote)
                        .foregroundStyle(.textSecondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .tint(.brand)
        .padding(.vertical, Spacing.xs)
        .frame(minHeight: Size.minimumHitTarget)
    }
}

/// The two branch rules, one of them picked. `selected` is `nil` for a repo
/// with no rule of its own.
struct BranchRuleChoice: View {
    let selected: BranchRule?
    let choose: (BranchRule) -> Void

    @ScaledMetric(relativeTo: .title3) private var scaledMark: CGFloat = 28

    /// The mark grows with the text, up to the smallest hit target.
    private var mark: CGFloat { min(scaledMark, Size.minimumHitTarget) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach([BranchRule.defaultBranchOnly, .anyBranch], id: \.self) { rule in
                row(rule, isSelected: rule == selected)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func row(_ rule: BranchRule, isSelected: Bool) -> some View {
        Button {
            choose(rule)
        } label: {
            HStack(spacing: Spacing.m) {
                Group {
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .resizable()
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(Color.onBrand, Color.brand)
                    } else {
                        Image(systemName: "circle")
                            .resizable()
                            .foregroundStyle(.textSecondary)
                    }
                }
                .frame(width: mark, height: mark)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    CountsText.rule(rule)
                        .shippedFont(.title3)
                        .foregroundStyle(.textPrimary)
                    CountsText.ruleHelp(rule)
                        .shippedFont(.detail)
                        .foregroundStyle(.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, Spacing.m)
            .frame(maxWidth: .infinity, minHeight: Size.minimumHitTarget, alignment: .leading)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("whatCounts.rule.\(rule.rawValue)")
        .shippedAnimation(Motion.colorChange, value: isSelected)
    }
}
