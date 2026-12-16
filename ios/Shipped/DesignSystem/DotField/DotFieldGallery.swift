// DotFieldGallery.swift
// Every shape the dot field forms, in the onboarding's order and on its
// colours, with the moves between them: step through, or play them all.
// Debug-only, so its fixture text is not localised. The scene launcher
// (#88) registers it.
import SharedKit
import SwiftUI

#if DEBUG
struct DotFieldGallery: View {
    private enum Ground {
        /// Orange, dots in black.
        case brand
        /// The canvas, dots in the text colour.
        case canvas
        /// Black whatever the appearance, as the prototype's black steps.
        case black
    }

    private struct Entry {
        let name: String
        let shape: DotShape
        let ground: Ground
        var tint: Color?
        var hasLabel = false
        /// The practice lock, which "Ship a test commit" fills.
        var isPractice = false
    }

    /// The prototype's 28 days of commits, oldest first.
    private static let days = [4, 7, 6, 2, 9, 0, 1, 5, 3, 8, 6, 11, 0, 3, 7, 4, 6, 5, 10, 2, 0, 6, 9, 3, 5, 7, 1, 3]

    @State private var index = 0
    @State private var commits = 0
    @State private var lit = false
    @State private var week = [true, true, true, true, true, false, false]
    @State private var ripple: DotRipple?
    @State private var playing = false
    @Environment(\.colorScheme) private var colorScheme

    private var scenes: [Entry] {
        [
            Entry(name: "1 Social feeds", shape: .symbol(.heart), ground: .brand),
            Entry(name: "1 Videos", shape: .symbol(.video), ground: .brand),
            Entry(name: "1 Group chats", shape: .symbol(.chat), ground: .brand),
            Entry(name: "1 Games", shape: .symbol(.game), ground: .brand),
            Entry(name: "2 Locked, \(commits) of 3", shape: .lock(fill: Double(commits) / 3), ground: .brand, isPractice: true),
            Entry(name: "3 Open", shape: .symbol(.check), ground: .canvas, hasLabel: true),
            Entry(name: "4 Day 2, locked", shape: .lock(fill: 2.0 / 3), ground: .brand),
            Entry(name: "4 2-day streak", shape: .number(2), ground: .black, tint: .brand),
            Entry(name: "5 Connect GitHub", shape: .symbol(.commit), ground: .brand),
            Entry(name: "8 Which days count", shape: .week(days: week), ground: .black, tint: .brand),
            Entry(name: "9 Screen Time", shape: .symbol(.lock), ground: .canvas),
            Entry(name: "10 Choose apps", shape: .symbol(.apps), ground: .canvas),
            Entry(name: "12 Paywall", shape: .commitGrid(days: Self.days), ground: .brand),
            Entry(name: "12 Trial reminder", shape: .symbol(.bell), ground: .brand),
            Entry(name: "13 Go ship", shape: .flame(lit: lit), ground: .black, tint: .textSecondary),
            Entry(name: "13 Goal met", shape: .symbol(.check), ground: .brand),
            Entry(name: "A two-digit number", shape: .number(15), ground: .black, tint: .brand),
        ]
    }

    var body: some View {
        let scene = scenes[index]
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text(verbatim: scene.name)
                .shippedFont(.eyebrow)
            DotField(
                shape: scene.shape,
                tint: scene.tint ?? (scene.ground == .brand ? .onBrand : .textPrimary),
                label: scene.hasLabel ? Text(verbatim: "Apps open") : nil,
                ripple: ripple
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            controls(for: scene)
        }
        .padding(Spacing.screen)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(scene.ground == .brand ? Color.onBrand : Color.textPrimary)
        .background(scene.ground == .brand ? Color.brand : Color.canvas)
        .environment(\.colorScheme, scene.ground == .black ? .dark : colorScheme)
        .task(id: playing) {
            // Play all: a step every 1.6 s, shipping the practice commits
            // and lighting the flame on the way.
            while playing {
                try? await Task.sleep(for: .seconds(1.6))
                guard playing else { break }
                playStep()
            }
        }
    }

    @ViewBuilder
    private func controls(for scene: Entry) -> some View {
        VStack(spacing: Spacing.s) {
            switch scene.shape {
            case .lock where scene.isPractice:
                Button {
                    if commits >= 3 { commits = 0 } else { shipTestCommit() }
                } label: {
                    Text(verbatim: commits >= 3 ? "Start again" : "Ship a test commit")
                }
                .buttonStyle(.shippedOnBrand)
            case .flame:
                Button {
                    lit.toggle()
                } label: {
                    Text(verbatim: lit ? "Put it out" : "Ship the first commit")
                }
                .buttonStyle(.shippedPrimary)
            case .week:
                HStack {
                    ForEach(0..<7, id: \.self) { day in
                        Button {
                            week[day].toggle()
                            ripple = .day(day, id: (ripple?.id ?? 0) + 1)
                        } label: {
                            Text(verbatim: ["M", "T", "W", "T", "F", "S", "S"][day])
                                .frame(maxWidth: .infinity, minHeight: Size.minimumHitTarget)
                        }
                        .accessibilityValue(Text(verbatim: week[day] ? "On" : "Off"))
                    }
                }
            default:
                EmptyView()
            }
            HStack(spacing: Spacing.s) {
                Button { advance(by: -1) } label: { Text(verbatim: "Back") }
                    .buttonStyle(.shippedSecondary)
                Button { playing.toggle() } label: { Text(verbatim: playing ? "Stop" : "Play all") }
                    .buttonStyle(.shippedSecondary)
                Button { advance(by: 1) } label: { Text(verbatim: "Next") }
                    .buttonStyle(.shippedPrimary)
            }
        }
    }

    private func shipTestCommit() {
        commits += 1
        ripple = .commit((ripple?.id ?? 0) + 1)
    }

    private func playStep() {
        let scene = scenes[index]
        if scene.isPractice, commits < 3 {
            shipTestCommit()
        } else if case .flame(lit: false) = scene.shape {
            lit = true
        } else {
            advance(by: 1)
        }
    }

    /// Moves to another scene, starting it afresh.
    private func advance(by step: Int) {
        let count = scenes.count
        index = ((index + step) % count + count) % count
        commits = 0
        lit = false
    }
}

#Preview("Light") { DotFieldGallery() }
#Preview("Dark") { DotFieldGallery().environment(\.colorScheme, .dark) }
#endif
