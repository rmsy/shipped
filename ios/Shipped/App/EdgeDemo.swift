// EdgeDemo.swift
// THROWAWAY prototype for #431: draws each option for keeping scrolled rows
// clear of the status bar, picked by launch arguments. Never merged.
//
//   -edge none|material|system|navbar   the option (default none = main)
//   -edgeStyle soft|hard                system only
//   -edgeBar <pt>                       system only: the empty bar's height
//   -scrollTo <pt>                      scroll this far, 1 s after appearing
//   -tab today|history|you  -push settings|goal|help|notifications|subscription
import SwiftUI
import SharedKit

enum EdgeDemo {
    enum Option: String { case none, material, system, navbar }

    static func value(_ flag: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    static let option = value("-edge").flatMap(Option.init) ?? .none
    static let isSoft = value("-edgeStyle") != "hard"
    static let barHeight = value("-edgeBar").flatMap(Double.init) ?? 1
    static let scrollTo = value("-scrollTo").flatMap(Double.init) ?? 0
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

    /// Put on the ScrollView itself.
    func edgeDemo() -> some View { modifier(EdgeDemoModifier()) }
}

private struct EdgeDemoModifier: ViewModifier {
    @State private var position = ScrollPosition(edge: .top)
    @State private var isScrolled = false

    func body(content: Content) -> some View {
        edge(content.scrollPosition($position))
            .task {
                guard EdgeDemo.scrollTo > 0 else { return }
                try? await Task.sleep(for: .seconds(1))
                position.scrollTo(y: EdgeDemo.scrollTo)
            }
    }

    @ViewBuilder private func edge(_ scroll: some View) -> some View {
        switch EdgeDemo.option {
        case .none, .navbar:
            scroll
        case .material:
            scroll
                .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 1 } action: {
                    isScrolled = $1
                }
                .overlay {
                    GeometryReader { proxy in
                        Rectangle()
                            .fill(.bar)
                            .frame(height: proxy.safeAreaInsets.top)
                            .offset(y: -proxy.safeAreaInsets.top)
                            .opacity(isScrolled ? 1 : 0)
                    }
                    .allowsHitTesting(false)
                }
        case .system:
            if #available(iOS 26, *) {
                scroll
                    .safeAreaBar(edge: .top, spacing: 0) { Color.clear.frame(height: EdgeDemo.barHeight) }
                    .scrollEdgeEffectStyle(EdgeDemo.isSoft ? .soft : .hard, for: .top)
            } else {
                scroll
            }
        }
    }
}
