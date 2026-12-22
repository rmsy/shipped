// SidewaysPan.swift
import SwiftUI
import UIKit

/// A finger moving sideways on a page that scrolls: the goal's dial, and the
/// signature at accessibility text sizes. One that sets off up or down is
/// the page's, and scrolls it from here too. UIKit's pan, since a
/// `DragGesture` keeps the page from scrolling whichever way it goes. Not for
/// a row of buttons, which take the finger before it.
struct SidewaysPan: UIGestureRecognizerRepresentable {
    enum Phase {
        case began, moved
        /// Lifted, at `velocity`; 0 when the pan was cut short.
        case ended
    }

    struct Value {
        /// Where the finger went down.
        let start: CGPoint
        let location: CGPoint
        /// Points a second, sideways.
        let velocity: CGFloat
    }

    var isEnabled = true
    let action: (Phase, Value) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        pan.isEnabled = isEnabled
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        if pan.isEnabled != isEnabled { pan.isEnabled = isEnabled }
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let location = context.converter.localLocation
        if pan.state == .began {
            let moved = pan.translation(in: pan.view)
            context.coordinator.start = CGPoint(x: location.x - moved.x, y: location.y - moved.y)
        }
        func send(_ phase: Phase, velocity: CGFloat = 0) {
            action(phase, Value(start: context.coordinator.start, location: location, velocity: velocity))
        }
        switch pan.state {
        case .began: send(.began)
        case .changed: send(.moved)
        case .ended: send(.ended, velocity: pan.velocity(in: pan.view).x)
        case .cancelled, .failed: send(.ended)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        fileprivate var start: CGPoint = .zero

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }
    }
}
