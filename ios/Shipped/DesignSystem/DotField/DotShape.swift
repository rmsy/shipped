// DotShape.swift
// What the dot field can show, and how each shape moves, from the
// onboarding prototype's index.html (#107). Every number here is the
// prototype's.
import Foundation

/// A silhouette the dots can form. The outlines are the prototype's SVG
/// paths, drawn in a 100-unit box.
enum DotSymbol: String, CaseIterable, Hashable {
    /// Step 1's answers to "What's distracting you?".
    case heart, video, chat, game
    /// The lock of the practice steps and of Screen Time.
    case lock
    /// Apps opening, and the goal met.
    case check
    /// Choose apps.
    case apps
    /// Connect GitHub.
    case commit
    /// The trial reminder.
    case bell
    /// Go ship.
    case flame

    /// The size the prototype draws it at, in points of its 390-point
    /// phone: `form(symbol, cy, size)`.
    var size: Double {
        switch self {
        case .heart, .video, .chat, .game: return 231
        case .lock: return 221
        case .check: return 237
        case .apps: return 205
        case .commit: return 238
        case .bell: return 220
        case .flame: return 276
        }
    }
}

/// One thing the dot field shows. Changing to a shape with a different
/// layout sends the dots there; changing only a lock's fill or lighting the
/// flame animates in place, as the prototype does.
enum DotShape: Hashable {
    /// A number in heavy system digits ("2" for a 2-day streak). Reads
    /// best up to two digits; wider numbers are narrowed to fit, as the
    /// prototype's `fillText(…, 300)` does.
    case number(Int)
    /// A silhouette, still, with nothing filling it.
    case symbol(DotSymbol)
    /// The practice lock, filled from the bottom as commits arrive: 0 is
    /// locked (every dot dim), 1 is open (every dot solid).
    case lock(fill: Double)
    /// The flame of Go ship: grey and slow until the first real commit,
    /// then lit from the base up.
    case flame(lit: Bool)
    /// The paywall's pulsing grid: 28 days of commits, oldest first, one
    /// column a day, up to 10 dots a column.
    case commitGrid(days: [Int])
    /// Which days count: seven bars, Monday first, tall when on and a
    /// quiet line when off.
    case week(days: [Bool])

    /// What decides where the dots sit. Shapes with the same key share a
    /// layout, so moving between them does not scatter the dots.
    var layoutKey: DotLayoutKey {
        switch self {
        case .number(let value): return .number(max(0, value))
        case .symbol(let symbol): return .symbol(symbol)
        case .lock: return .symbol(.lock)
        case .flame: return .symbol(.flame)
        case .commitGrid(let days): return .commitGrid(days)
        case .week(let days): return .week(days)
        }
    }

    /// How far the dots swing out on their way here, as a share of where
    /// they land. The prototype's `scatter`: wide for the check ("success"),
    /// less for the streak number, none for the week.
    var scatter: Double {
        switch self {
        case .symbol(.check): return 1.32
        case .number: return 0.92
        case .week: return 0
        default: return 0.38
        }
    }

    /// How long the dots take to arrive: the prototype's `morph(…, ms)`,
    /// 730 ms, or 300 ms between week patterns.
    var duration: Double {
        if case .week = self { return 0.3 }
        return 0.73
    }

    /// The grid stays put: no tilt, no breathing, no push from a finger.
    var isFixed: Bool {
        if case .commitGrid = self { return true }
        return false
    }

    /// The flame breathes and tilts at 0.48 of the others' pace.
    var tempo: Double {
        if case .flame = self { return 0.48 }
        return 1
    }

    /// The height, in reference points, the shape needs. The field scales
    /// to its container's width, unless the container is too short for
    /// this.
    var referenceHeight: Double {
        switch self {
        case .commitGrid: return 110
        case .week: return 160
        default: return 300
        }
    }
}

/// Where the dots sit, without the state (a lock's fill, a lit flame) that
/// only changes how they are drawn.
enum DotLayoutKey: Hashable {
    case number(Int)
    case symbol(DotSymbol)
    case commitGrid([Int])
    case week([Bool])
}

/// One dot at rest, in reference points from the shape's centre: the field
/// is 390 points wide, the prototype's phone, and scales to its container.
struct Dot: Equatable {
    var x: Double
    var y: Double
    /// Depth from the silhouette's edge; deeper dots tilt further.
    var z: Double
    var r: Double
    var alpha: Double = 1
    /// The flame only: milliseconds after lighting before this dot catches.
    var delay: Double = 0
    /// The flame only: where on the fire ramp this dot settles.
    var heat: Double = 0
}

/// A ripple through the dots, from a point in reference points from the
/// shape's centre. A new `id` starts a new ripple.
struct DotRipple: Equatable {
    var id: Int
    var x: Double
    var y: Double
    var force: Double

    /// A commit arriving: from the count under the lock, as the practice
    /// steps' `wave(195, 491, 1.45)` does.
    static func commit(_ id: Int) -> DotRipple {
        DotRipple(id: id, x: 0, y: 93, force: 1.45)
    }

    /// A day toggled on the week, as `wave(center(i), 410, .55)` does.
    static func day(_ index: Int, id: Int) -> DotRipple {
        DotRipple(id: id, x: DotLayouts.weekCenter(index), y: 0, force: 0.55)
    }
}
