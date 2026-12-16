// ContrastEdge.swift
// Under Increase Contrast, a surface that sits on a near colour (a card, a
// History cell) gets a hairline edge, so its shape doesn't rest on a small
// change of grey. One modifier, so every surface does it the same way.
import SwiftUI
import SharedKit

private struct IncreasedContrastEdge<S: InsettableShape>: ViewModifier {
    let shape: S
    let isActive: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content.overlay {
            if isActive, contrast == .increased {
                shape.strokeBorder(.hairline, lineWidth: 1)
            }
        }
    }
}

extension View {
    func increasedContrastEdge<S: InsettableShape>(_ shape: S, when isActive: Bool = true) -> some View {
        modifier(IncreasedContrastEdge(shape: shape, isActive: isActive))
    }
}
