// StatusBarFade.swift
// Keeps what scrolls clear of the clock and battery on a screen with no
// navigation bar (#431): it fades out just before it reaches them. A
// screen with a navigation bar doesn't need it: iOS fades rows there itself.
import SwiftUI

extension View {
    /// Fades this view out as it scrolls up past the bottom of the
    /// `inset`, the page's top safe area: the status bar and any bar under
    /// it. Until the view has scrolled up under the inset, nothing changes.
    ///
    /// Put it on the content of a `ScrollView`, not on the scroll view, and
    /// leave out a background that scrolls with it, so only text fades. The
    /// scroll view starts at the top safe area, which reaches the top of
    /// the window.
    func fadesUnderStatusBar(inset: CGFloat) -> some View {
        modifier(StatusBarFadeModifier(fade: StatusBarFade(inset: inset)))
    }
}

/// The fade for a top safe area `inset` tall. Pure, for the tests.
struct StatusBarFade {
    let inset: CGFloat

    /// How tall the fade is. It ends at the inset's bottom. Short, so it
    /// stays below the clock, or below a bar's button; on a phone whose
    /// inset is the status bar alone, a quarter of it.
    var length: CGFloat { min(Spacing.m, inset / 4) }

    /// Everything above this is hidden, from the top of the window.
    var hiddenHeight: CGFloat { inset - length }

    /// Whether content whose top is at `top` in the window has scrolled
    /// under the inset. Half a point allows for rounding.
    func covers(contentAt top: CGFloat) -> Bool { top < inset - 0.5 }
}

private struct StatusBarFadeModifier: ViewModifier {
    let fade: StatusBarFade

    /// How far past its own edges the content may draw and still show, for
    /// dots that fly in.
    private static let overflow: CGFloat = 400

    func body(content: Content) -> some View {
        content.mask {
            GeometryReader { proxy in
                let top = proxy.frame(in: .global).minY
                // At rest the top shows too, so what draws above the
                // content isn't cut off.
                let above = fade.covers(contentAt: top) ? Color.clear : Color.black
                VStack(spacing: 0) {
                    above
                        .frame(height: fade.hiddenHeight)
                    LinearGradient(colors: [above, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: fade.length)
                    Color.black
                }
                // From the top of the window to past the content's bottom.
                .frame(height: max(top, 0) + proxy.size.height + Self.overflow)
                .offset(y: -top)
            }
            .padding(.horizontal, -Self.overflow)
        }
    }
}

#if DEBUG
#Preview("Scrolled") {
    GeometryReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.m) {
                ForEach(1..<40) { row in
                    Text(verbatim: "Row \(row)").shippedFont(.title)
                }
            }
            .frame(maxWidth: .infinity)
            .fadesUnderStatusBar(inset: proxy.safeAreaInsets.top)
        }
        .defaultScrollAnchor(.bottom)
    }
    .background(.brand)
}
#endif
