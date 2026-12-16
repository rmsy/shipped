// DotFieldEngine.swift
// The dot field's state and the maths of one frame, ported line by line
// from the prototype's `morph` and `draw` (#107). Pure: no SwiftUI, so the
// tests can step it through time. Times here are in milliseconds, as in
// the prototype.
import Foundation

/// How the field moves from one shape to the next.
enum DotTransitionStyle: Equatable {
    /// The dots scatter and gather: the prototype's morph.
    case fly
    /// Reduce Motion: the old shape fades out as the new one fades in, and
    /// nothing moves.
    case crossFade

    init(reduceMotion: Bool) {
        self = reduceMotion ? .crossFade : .fly
    }

    /// The cross-fade's length, in milliseconds: the design system's fade.
    static let crossFadeDuration: Double = 300
}

enum DotColor: Hashable {
    /// The colour the field is given.
    case tint
    /// A step on the flame's fire ramp, 0 (deep orange) to 8 (near white).
    case fire(Int)
}

/// A dot as drawn in one frame, in reference points from the shape's
/// centre.
struct RenderedDot: Equatable {
    var x: Double
    var y: Double
    var r: Double
    var alpha: Double
    var color: DotColor
}

/// The pool of light under a lit flame, centred across the field.
struct FireGlow: Equatable {
    var y: Double
    var radius: Double
    var alpha: Double
}

struct DotFrame: Equatable {
    var dots: [RenderedDot] = []
    var glow: FireGlow?
    /// The last hot dots drifting free of the flame's tips, under the rest.
    var embers: [RenderedDot] = []
}

/// A frame and how strongly to draw it. A cross-fade draws two.
struct DotLayer: Equatable {
    var frame: DotFrame
    var opacity: Double
}

final class DotFieldEngine {
    private struct Particle {
        var from: Dot
        var to: Dot
    }

    private struct Ripple {
        var x: Double
        var y: Double
        var force: Double
        var start: Double
    }

    private var shape: DotShape?
    private var layoutKey: DotLayoutKey?
    private var particles: [Particle] = []
    private var morphStart = -Double.infinity
    private var morphDuration: Double = 730
    private var fill: Double = 0
    private var priorFill: Double = 0
    private var filledAt = -Double.infinity
    private var litAt: Double?
    private var ripples: [Ripple] = []
    private var fade: (frame: DotFrame, start: Double)?
    private let epoch: TimeInterval

    /// Where a finger is, in reference points from the shape's centre.
    var touch: DotPoint?

    init(epoch: TimeInterval = Date.timeIntervalSinceReferenceDate) {
        self.epoch = epoch
    }

    /// `now` as the prototype's clock: milliseconds since the engine began.
    private func millis(_ now: TimeInterval) -> Double {
        (now - epoch) * 1000
    }

    /// The dots of a layout, sculpted once per app run.
    func layout(_ key: DotLayoutKey) -> [Dot] {
        DotLayoutCache.shared.dots(for: key)
    }

    /// How many dots are moving, the ones fading to nothing included.
    var particleCount: Int { particles.count }

    // MARK: Changing shape

    /// Shows `shape` from `now`. A new layout sends the dots there; a
    /// lock's new fill rises over 350 ms; lighting the flame starts its
    /// wave. With `.crossFade`, everything lands at once and the frame
    /// before fades out over it.
    func show(_ shape: DotShape, at now: TimeInterval, style: DotTransitionStyle) {
        let ms = millis(now)
        if style == .crossFade {
            fade = (frame: self.shape == nil ? DotFrame() : frame(atMillis: ms, still: true), start: ms)
        } else {
            fade = nil
        }

        let key = shape.layoutKey
        var wasLock = false
        if case .lock = self.shape { wasLock = true }
        let moved = key != layoutKey
        if moved {
            morph(to: layout(key), at: ms, duration: shape.duration * 1000)
            layoutKey = key
        }
        if case .lock(let newFill) = shape {
            let target = dotClamp(newFill)
            if moved || !wasLock {
                priorFill = target
                fill = target
                filledAt = -.infinity
            } else if target != fill {
                // The prototype's `beat`: rise from the last target.
                priorFill = fill
                fill = target
                filledAt = ms
            }
        }
        if case .flame(let lit) = shape, lit {
            if litAt == nil { litAt = ms }
        } else {
            litAt = nil
        }
        self.shape = shape

        if style == .crossFade {
            morphStart = -.infinity
            filledAt = -.infinity
            if litAt != nil { litAt = -.infinity }
        }
    }

    /// The prototype's `morph`: pair every dot now showing with one of the
    /// next layout, spreading the shorter list over the longer. Surplus
    /// dots fly to a twin's place and shrink to nothing.
    private func morph(to next: [Dot], at ms: Double, duration: Double) {
        let current = particles.map { live($0, age: age(at: ms), scatter: shape?.scatter ?? 0) }
        morphStart = ms
        morphDuration = duration
        guard !next.isEmpty else {
            particles = current.map { dot in
                var gone = dot
                gone.r = 0
                gone.alpha = 0
                return Particle(from: dot, to: gone)
            }
            return
        }
        let n = max(current.count, next.count)
        var paired: [Particle] = []
        paired.reserveCapacity(n)
        for i in 0..<n {
            let a = i * current.count / n
            let b = i * next.count / n
            let start = current.isEmpty ? Dot(x: 0, y: 0, z: 0, r: 0, alpha: 0) : current[a]
            var end = next[b]
            if i > 0, b == (i - 1) * next.count / n {
                end.r = 0
                end.alpha = 0
            }
            paired.append(Particle(from: start, to: end))
        }
        particles = paired
    }

    private func age(at ms: Double) -> Double {
        (ms - morphStart) / morphDuration
    }

    /// Where a dot is `age` of the way through a morph (1 or more: landed).
    /// Each dot leaves a little later the further right it lands, eases in
    /// and out, and swings out along a curl on the way.
    private func live(_ particle: Particle, age: Double, scatter: Double) -> Dot {
        let b = particle.to
        guard age < 1 else { return b }
        let a = particle.from
        let u = dotClamp((age - 0.23 * ((b.x + DotLayouts.referenceWidth / 2) / DotLayouts.referenceWidth)) / 0.77)
        let k = u * u * (3 - 2 * u)
        let curl = sin(Double.pi * k)
        var c = b
        c.x = dotLerp(a.x, b.x, k) + curl * ((b.y - a.y) * 0.23 + b.x * scatter)
        c.y = dotLerp(a.y, b.y, k) + curl * ((a.x - b.x) * 0.23 + b.y * scatter)
        c.z = dotLerp(a.z, b.z, k)
        c.r = dotLerp(a.r, b.r, k)
        c.alpha = dotLerp(a.alpha, b.alpha, k)
        return c
    }

    // MARK: Touch

    /// Sends a ripple through the dots. Nothing under Reduce Motion.
    func ripple(_ ripple: DotRipple, at now: TimeInterval, reduceMotion: Bool) {
        guard !reduceMotion else { return }
        ripples.append(Ripple(x: ripple.x, y: ripple.y, force: ripple.force, start: millis(now)))
        if ripples.count > 4 { ripples.removeFirst() }
    }

    /// A finger coming down. Near the shape it sends a soft ripple and
    /// returns true, for a soft tap of haptics.
    func touchBegan(at point: DotPoint, now: TimeInterval, reduceMotion: Bool) -> Bool {
        touch = point
        guard abs(point.y) < 150 else { return false }
        ripple(DotRipple(x: point.x, y: point.y, force: 0.65), at: now, reduceMotion: reduceMotion)
        return true
    }

    // MARK: Drawing

    /// What to draw at `now`: one layer, or two during a cross-fade.
    func layers(at now: TimeInterval, reduceMotion: Bool) -> [DotLayer] {
        let ms = millis(now)
        let current = frame(atMillis: ms, still: reduceMotion)
        guard let fade else { return [DotLayer(frame: current, opacity: 1)] }
        let progress = dotClamp((ms - fade.start) / DotTransitionStyle.crossFadeDuration)
        guard progress < 1 else {
            self.fade = nil
            return [DotLayer(frame: current, opacity: 1)]
        }
        let eased = progress * progress * (3 - 2 * progress)
        return [DotLayer(frame: fade.frame, opacity: 1 - eased), DotLayer(frame: current, opacity: eased)]
    }

    /// The prototype's `draw`, for one frame. `still` is Reduce Motion:
    /// every shape at rest, nothing breathing, tilting or following a
    /// finger.
    func frame(at now: TimeInterval, still: Bool) -> DotFrame {
        frame(atMillis: millis(now), still: still)
    }

    private func frame(atMillis ms: Double, still: Bool) -> DotFrame {
        guard let shape else { return DotFrame() }
        let progress = still ? 2 : age(at: ms)
        let t = still ? 0 : ms * 0.001
        let fixed = shape.isFixed
        let scatter = shape.scatter
        var flame = false
        var lockFill = false
        switch shape {
        case .flame: flame = true
        case .lock: lockFill = true
        default: break
        }
        var litMs: Double?
        if flame, let litAt {
            litMs = still ? .infinity : ms - litAt
        }
        ripples.removeAll { ms - $0.start >= 850 }

        var frame = DotFrame()
        if let litMs { firelight(litMs, t: t, into: &frame) }

        let tempo = t * shape.tempo
        let tiltX = still ? 0 : sin(tempo * 1.62) * 0.18
        let tiltY = still ? 0 : cos(tempo * 1.31) * 0.094
        // The lock fills from the bottom: dots below the line are solid,
        // dots above it at 51%.
        let fillProgress = still ? 1 : dotClamp((ms - filledAt) / 350)
        let line = 110 - 220 * dotLerp(priorFill, fill, 1 - pow(1 - fillProgress, 3))
        let centreX = DotLayouts.referenceWidth / 2
        // Read once, not once a dot.
        let touch = self.touch
        let ripples = self.ripples

        frame.dots.reserveCapacity(particles.count)
        for particle in particles {
            let b = particle.to
            let c = live(particle, age: progress, scatter: scatter)
            if c.r < 0.06 { continue }
            var x = c.x
            var y = c.y
            var r = c.r
            var alpha = c.alpha
            var color = DotColor.tint
            if !fixed {
                x += (c.z - 19) * tiltX
                y += (c.z - 19) * tiltY
                if !still { r *= 1 + 0.088 * sin(tempo * 3 + (x + centreX) * 0.049 + y * 0.021) }
                if flame {
                    if let litMs, litMs > b.delay {
                        // The middle catches first. Each dot swells,
                        // flashes gold and cools to its place on the ramp.
                        let elapsed = litMs - b.delay
                        let flash = elapsed < 215 ? sin(Double.pi * elapsed / 215) : 0
                        color = .fire(Int((dotClamp(b.heat + 4.2 * flash, 0, 8) + 0.5).rounded(.down)))
                        x += b.x * 0.042 * flash
                        y -= 6 * flash
                        r *= 1 + 0.18 * flash
                    } else {
                        alpha *= 0.72
                    }
                }
                if lockFill {
                    alpha *= 0.51 + 0.49 * dotClamp((b.y - line + 4) / 8)
                }
            } else {
                alpha *= still ? 0.88 : 0.64 + 0.36 * cos(t * 1.44 + (x + centreX) * 0.028 + y * 0.023)
            }
            if !still {
                if let touch, !fixed {
                    let dx = x - touch.x
                    let dy = y - touch.y
                    let f = 1.22 * exp(-(dx * dx + dy * dy) / 2350)
                    x += dx * f
                    y += dy * f
                    r *= 1 - 0.33 * f
                }
                for ripple in ripples {
                    let dx = x - ripple.x
                    let dy = y - ripple.y
                    let d = (dx * dx + dy * dy).squareRoot() + 0.01
                    let life = (ms - ripple.start) / 850
                    let band = (d - life * 445) / 19
                    if abs(band) > 4 { continue }
                    let f = exp(-band * band) * (1 - life) * ripple.force
                    x += dx / d * 12 * f
                    y += dy / d * 12 * f
                    r *= 1 + 0.44 * f
                }
            }
            frame.dots.append(RenderedDot(x: x, y: y, r: r, alpha: dotClamp(alpha), color: color))
        }
        return frame
    }

    /// Where each ember starts, relative to the flame's centre, when it
    /// leaves (ms after lighting) and how far it drifts across.
    private static let embers: [(x: Double, y: Double, start: Double, drift: Double)] = [
        (-68, -58, 480, -13), (80, -38, 520, 16), (-78, -43, 610, -10),
        (-28, -124, 685, 12), (-16, -111, 755, 22),
    ]

    /// The prototype's `firelight`: a pool of light that rises from the
    /// base with the first pulse, and five embers that drift up and burn
    /// out in the first 1.35 s.
    private func firelight(_ ms: Double, t: Double, into frame: inout DotFrame) {
        let rise = dotClamp(ms / 720)
        let bloom = sin(Double.pi * dotClamp(ms / 1080))
        frame.glow = FireGlow(
            y: 122 - 100 * (1 - pow(1 - rise, 2)),
            radius: 64 + 106 * rise + 34 * bloom,
            alpha: dotClamp(ms / 85) * (0.21 + 0.24 * bloom + 0.018 * sin(t * 2.5))
        )
        guard ms <= 1350 else { return }
        for ember in Self.embers {
            let u = (ms - ember.start) / 580
            if u <= 0 || u >= 1 { continue }
            frame.embers.append(RenderedDot(
                x: ember.x + ember.drift * u + 4 * sin(6 * u),
                y: ember.y - 56 * u,
                r: 3 - 2 * u,
                alpha: sin(Double.pi * u),
                color: .fire(5)
            ))
        }
    }
}

func dotLerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
    a + (b - a) * t
}
