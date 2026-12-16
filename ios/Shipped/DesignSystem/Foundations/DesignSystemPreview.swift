// DesignSystemPreview.swift
// Wraps a part for its previews: on the screen's background, in light,
// dark or at the largest accessibility text size.
import SwiftUI

enum DesignSystemPreviewMode: CaseIterable {
    case light, dark, largestText
}

struct DesignSystemPreview<Content: View>: View {
    let mode: DesignSystemPreviewMode
    let content: Content

    init(_ mode: DesignSystemPreviewMode, @ViewBuilder content: () -> Content) {
        self.mode = mode
        self.content = content()
    }

    var body: some View {
        ScrollView {
            content
                .padding(Spacing.screen)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(.canvas)
        .foregroundStyle(.textPrimary)
        .environment(\.colorScheme, mode == .dark ? .dark : .light)
        .environment(\.dynamicTypeSize, mode == .largestText ? .accessibility5 : .large)
    }
}
