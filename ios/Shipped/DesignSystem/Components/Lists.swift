// Lists.swift
// Lists as on Settings, GitHub accounts and What counts: rows on the
// screen's own background, divided by hairlines, with no inset box around
// them. Rows are at least 44 points tall and, at accessibility text sizes,
// put their value under their label instead of beside it.
import SwiftUI
import SharedKit

/// Rows divided by hairlines. Wrap a row in a `NavigationLink` or `Button`
/// to make it tappable; the row draws the same either way.
struct ShippedList<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        Group(subviews: content) { subviews in
            VStack(spacing: 0) {
                ForEach(subviews) { subview in
                    subview
                    if subview.id != subviews.last?.id {
                        Hairline()
                    }
                }
            }
        }
    }
}

/// A one-point line in the hairline colour, as the boards draw it.
struct Hairline: View {
    var body: some View {
        Rectangle()
            .fill(.hairline)
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

/// A setting and its value: "Daily goal  5 commits".
struct ValueRow: View {
    let title: Text
    let value: Text?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ title: Text, value: Text? = nil) {
        self.title = title
        self.value = value
    }

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.m))
        layout {
            title
                .shippedFont(.rowLabel)
                .foregroundStyle(.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if !dynamicTypeSize.isAccessibilitySize {
                Spacer(minLength: 0)
            }
            if let value {
                value
                    .shippedFont(.rowValue)
                    .foregroundStyle(.textSecondary)
                    .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, Spacing.m)
        .frame(maxWidth: .infinity, minHeight: Size.minimumHitTarget, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// A large row with a second line: an account and its commits today, or
/// "Branches" and its rule.
struct DetailRow: View {
    let title: Text
    let detail: Text?

    init(_ title: Text, detail: Text? = nil) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            title
                .shippedFont(.title3)
                .foregroundStyle(.textPrimary)
            if let detail {
                detail
                    .shippedFont(.detail)
                    .foregroundStyle(.textSecondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, Spacing.l)
        .frame(maxWidth: .infinity, minHeight: Size.minimumHitTarget, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// A label over a group of rows ("Advanced").
struct ListSectionHeader: View {
    let title: Text

    init(_ title: Text) {
        self.title = title
    }

    var body: some View {
        title
            .shippedFont(.footnote)
            .foregroundStyle(.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A switch row ("Co-authored commits"), tinted orange.
struct ToggleRow: View {
    let title: Text
    @Binding var isOn: Bool

    init(_ title: Text, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            title
                .shippedFont(.rowLabel)
                .foregroundStyle(.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .tint(.brand)
        .padding(.vertical, Spacing.s)
        .frame(minHeight: Size.minimumHitTarget)
    }
}

#if DEBUG
struct ListsPreview: View {
    @State private var coAuthored = true

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xl) {
            ShippedList {
                ValueRow(Text(verbatim: "Daily goal"), value: Text(verbatim: "5 commits"))
                ValueRow(Text(verbatim: "Days"), value: Text(verbatim: "Mon to Fri"))
                ValueRow(Text(verbatim: "Day ends"), value: Text(verbatim: "4:00 AM"))
                ValueRow(Text(verbatim: "Help and feedback"))
            }
            ShippedList {
                DetailRow(Text(verbatim: "my-personal"), detail: Text(verbatim: "3 commits today"))
                DetailRow(Text(verbatim: "Branches"), detail: Text(verbatim: "Default branch only. 1 repo has its own rule."))
            }
            VStack(alignment: .leading, spacing: Spacing.xs) {
                ListSectionHeader(Text(verbatim: "Advanced"))
                ToggleRow(Text(verbatim: "Co-authored commits"), isOn: $coAuthored)
            }
        }
    }
}

#Preview("Light") { DesignSystemPreview(.light) { ListsPreview() } }
#Preview("Dark") { DesignSystemPreview(.dark) { ListsPreview() } }
#Preview("Largest text") { DesignSystemPreview(.largestText) { ListsPreview() } }
#endif
