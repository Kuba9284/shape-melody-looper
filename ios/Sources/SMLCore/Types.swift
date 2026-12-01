import Foundation

/// Axis-aligned rectangle in world units, same layout as the web `[x0, y0, x1, y1]` arrays (+y is down).
public struct Rect: Equatable {
    public var x0: Double, y0: Double, x1: Double, y1: Double
    public init(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) { self.x0 = x0; self.y0 = y0; self.x1 = x1; self.y1 = y1 }
    public static let zero = Rect(0, 0, 0, 0)

    /// Overlap test with the web's 0.5-unit epsilon, so exact touching (which is what a bounce is) doesn't count.
    @inline(__always) public func hits(_ b: Rect) -> Bool {
        x0 < b.x1 - 0.5 && x1 > b.x0 + 0.5 && y0 < b.y1 - 0.5 && y1 > b.y0 + 0.5
    }
}

/// One detected note. `strength` is native-only (drives haptic intensity); it never influences layout.
public struct Note: Equatable {
    public var t: Double
    public var f: Double
    public var hue: Int
    public var strength: Double
    public init(t: Double, f: Double, hue: Int, strength: Double = 0.8) { self.t = t; self.f = f; self.hue = hue; self.strength = strength }
}

/// A carved cave rectangle or a peg. `t` is the time the cube arrives (infinity for the tail cave).
public struct Block {
    public var r: Rect
    public var t: Double
    public var hue: Int
    public var sm: Bool
}

public struct PathPoint { public var t: Double, x: Double, y: Double }

/// Generator node: state at the start of flight `i` (see ARCHITECTURE.md section 4). A class, as in JS, because
/// nodes are mutated in place while the search backtracks.
public final class GenNode {
    var x: Double, y: Double, sx: Double, sy: Double, tp: Double
    var opts: [Int] = [0, 1]
    var oi = 0
    var chk = false
    var segOK = false
    var cid = 0, pid = 0
    var seg = Rect.zero, peg = Rect.zero
    var a = 0
    var sg = 0.0
    var hue = 0
    init(x: Double, y: Double, sx: Double, sy: Double, tp: Double) { self.x = x; self.y = y; self.sx = sx; self.sy = sy; self.tp = tp }
}

public final class Actor {
    public let sq: Double, pw: Double, ph: Double
    public let notes: [Note]
    public let small: Bool
    public var pts: [PathPoint] = []
    var st: [GenNode] = []
    public var spawnT: Double = 0
    public var endT: Double
    public var mp: (x: Double, y: Double) = (0, 0)
    // runtime animation state (not part of the layout)
    public var pulse: Double = 0
    public var fh: Int = 50
    init(sq: Double, pw: Double, ph: Double, notes: [Note], small: Bool, endT: Double) {
        self.sq = sq; self.pw = pw; self.ph = ph; self.notes = notes; self.small = small; self.endT = endT
    }
}

/// One bounce: when, which actor, color, contact point on the peg face and the outward normal (particles use it).
public struct HitEvent {
    public var t: Double
    public var actor: Int
    public var hue: Int
    public var cx: Double, cy: Double, nx: Double, ny: Double
    /// Native-only (drive haptics); never part of layout parity.
    public var strength: Double = 0.8
    public var freq: Double = 440
}

public struct Layout {
    public var U: Double, SQ: Double, PW: Double, PH: Double
    public var seed: UInt32
    public var actors: [Actor]
    public var caves: [Block]
    public var pegs: [Block]
    public var events: [HitEvent]
}

/// Position of a polyline actor at time `t` (constant velocity per segment, so linear interpolation is exact).
public func posAt(_ pts: [PathPoint], _ t: Double) -> (x: Double, y: Double) {
    var j = 0, lo = 0, hi = pts.count - 2
    while lo <= hi {
        let m = (lo + hi) >> 1
        if pts[m].t <= t { j = m; lo = m + 1 } else { hi = m - 1 }
    }
    let a = pts[j], b = pts[min(j + 1, pts.count - 1)]
    let u = clamp((t - a.t) / max(1e-3, b.t - a.t), 0, 1)
    return (a.x + (b.x - a.x) * u, a.y + (b.y - a.y) * u)
}

// Layouts are built on a background task and handed to the main actor once, then only read (animation state on
// `Actor` is touched from the render loop alone), so crossing isolation boundaries is safe in practice.
extension Rect: @unchecked Sendable {}
extension Note: @unchecked Sendable {}
extension Block: @unchecked Sendable {}
extension HitEvent: @unchecked Sendable {}
extension Layout: @unchecked Sendable {}
extension Actor: @unchecked Sendable {}
extension GenNode: @unchecked Sendable {}
extension PathPoint: @unchecked Sendable {}
