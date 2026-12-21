// EdgeDemo.swift
// THROWAWAY prototype for #431: draws each option for keeping scrolled rows
// clear of the status bar, picked by launch arguments. Never merged.
//
//   -edge none|material|system|navbar|fade   the option (default none = main)
//   -edgeStyle soft|hard                system only
//   -edgeBar <pt>                       system only: the empty bar's height (default 0)
//   -edgeContent small|clear|space|solid|...  system only: what the bar holds. It
//                                       must be something iOS counts: a clear view
//                                       draws no effect, a blank Text does
//   -edgeMaterial bar|thin|regular|thick  material only (default ultra thin; .bar
//                                       is a cream slab over the orange screen)
//   -scrollTo <pt>                      scroll this far, 1 s after appearing
//   -edgeExtra <pt>                     empty space under the content, to scroll
//                                       further than the screen really can
//   -tab today|history|you  -push settings|goal|help|notifications|subscription
import SwiftUI
import SharedKit

enum EdgeDemo {
    enum Option: String { case none, material, system, navbar, fade }

    static func value(_ flag: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    static let option = value("-edge").flatMap(Option.init) ?? .none
    static let isSoft = value("-edgeStyle") != "hard"
    static let barHeight = value("-edgeBar").flatMap(Double.init) ?? 0
    static let barContent = value("-edgeContent") ?? "small"
    static let scrollTo = value("-scrollTo").flatMap(Double.init) ?? 0
    static let extraBottom = value("-edgeExtra").flatMap(Double.init) ?? 0
    static let tab = value("-tab").flatMap(AppTab.init) ?? .today
    static var path: [Route] {
        switch value("-push") {
        case "settings": return [.settings]
        case "goal": return [.settings, .settingsPage(.goal)]
        case "help": return [.settings, .help]
        case "notifications": return [.settings, .notifications]
        case "subscription": return [.settings, .subscription]
        default: return []
        }
    }
    static var material: AnyShapeStyle {
        switch value("-edgeMaterial") {
        case "thin": return AnyShapeStyle(.thinMaterial)
        case "regular": return AnyShapeStyle(.regularMaterial)
        case "thick": return AnyShapeStyle(.thickMaterial)
        case "bar": return AnyShapeStyle(.bar)
        default: return AnyShapeStyle(.ultraThinMaterial)
        }
    }
    static var navBar: Visibility { option == .navbar ? .visible : .hidden }
}

extension View {
    /// The navigation bar option's title; every other option leaves the
    /// screen as it is on main.
    @ViewBuilder func edgeDemoTitle(_ title: Text, large: Bool = false) -> some View {
        if EdgeDemo.option == .navbar {
            navigationTitle(title).navigationBarTitleDisplayMode(large ? .large : .inline)
        } else {
            self
        }
    }

    /// The `fade` option. Put on text inside a ScrollView, not on the
    /// ScrollView: it fades out as it passes behind the status bar, so
    /// whatever background is there stays as it is, on every iOS version.
    /// `inset` is the screen's top safe area.
    @ViewBuilder func edgeDemoFade(under inset: CGFloat) -> some View {
        if EdgeDemo.option == .fade {
            mask {
                GeometryReader { proxy in
                    let top = proxy.frame(in: .global).minY
                    VStack(spacing: 0) {
                        Color.clear.frame(height: inset * 0.75)
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                            .frame(height: inset * 0.25)
                        Color.black
                    }
                    // From the screen's top to this view's bottom.
                    .frame(height: max(inset, top + proxy.size.height + 40))
                    .offset(y: -top)
                }
                .padding(.horizontal, -Spacing.screen)
            }
        } else {
            self
        }
    }

    /// Put on the ScrollView itself.
    func edgeDemo() -> some View { modifier(EdgeDemoModifier()) }
}

private struct EdgeDemoModifier: ViewModifier {
    @State private var position = ScrollPosition(edge: .top)
    @State private var isScrolled = false

    func body(content: Content) -> some View {
        edge(content.contentMargins(.bottom, EdgeDemo.extraBottom, for: .scrollContent).scrollPosition($position))
            .task {
                guard EdgeDemo.scrollTo > 0 else { return }
                try? await Task.sleep(for: .seconds(1))
                position.scrollTo(y: EdgeDemo.scrollTo)
            }
    }

    @ViewBuilder private func edge(_ scroll: some View) -> some View {
        switch EdgeDemo.option {
        case .none, .navbar, .fade:
            scroll
        case .material:
            scroll
                .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 1 } action: {
                    isScrolled = $1
                }
                .overlay {
                    GeometryReader { proxy in
                        Rectangle()
                            .fill(EdgeDemo.material)
                            .frame(height: proxy.safeAreaInsets.top)
                            .offset(y: -proxy.safeAreaInsets.top)
                            .opacity(isScrolled ? 1 : 0)
                    }
                    .allowsHitTesting(false)
                }
        case .system:
            if #available(iOS 26, *) {
                scroll
                    .safeAreaBar(edge: .top, spacing: 0) { EdgeDemoBar() }
                    .scrollEdgeEffectStyle(EdgeDemo.isSoft ? .soft : .hard, for: .top)
            } else {
                scroll
            }
        }
    }
}

/// The bar `system` hangs the edge effect on.
private struct EdgeDemoBar: View {
    var body: some View {
        content.frame(maxWidth: .infinity).frame(height: EdgeDemo.barHeight).accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        switch EdgeDemo.barContent {
        case "space": Text(verbatim: " ")
        case "small": Text(verbatim: " ").font(.system(size: 1))
        case "text": Text(verbatim: "Shipped").opacity(0.011)
        case "wide": Text(verbatim: String(repeating: "M", count: 60)).lineLimit(1).opacity(0.011)
        case "fill": Rectangle().fill(.canvas).opacity(0.011)
        case "solid": Rectangle().fill(.canvas)
        case "button": Button { } label: { Color.clear }.disabled(true)
        default: Color.clear
        }
    }
}
