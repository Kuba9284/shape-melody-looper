import Foundation

/// Port of the web world generator: `gen` (DFS with backtracking), `build` (main cube + helper cubes + events).
/// Translated nearly line-for-line from index.html so layouts are identical for the same notes, duration and settings.
/// See ARCHITECTURE.md sections 6-7 and AGENTS.md section 5 (invariants). Do not introduce any other RNG source here.
private final class Burst { var notes: [Note] = [] }
private final class Slot { var last = -9.0; var b = Burst() }

public final class LayoutGenerator {
    private let S: Settings
    private let ALL: [Note]
    private let T: Double

    private var U = 250.0, SQ = 11.0, PW = 7.0, PH = 26.0
    private var SEED: UInt32 = 7
    private var caves: [Block] = []
    private var pegs: [Block] = []
    private var SGm: [Int: [Int]] = [:]   // cave grid: cell key -> cave ids
    private var PGm: [Int: [Int]] = [:]   // peg grid:  cell key -> peg ids
    private let GC = 64.0
    /// Free-standing walls (native-only, `S.walls == "tight"`): small rectangles that may sit anywhere along the cube's contact face
    /// (centred or slid to either side) instead of one fixed 26-unit peg centred on the cube. Smaller, offset walls collide with fewer
    /// earlier flights, so the search finds a path for notes much closer together. Classic mode is the web algorithm, untouched.
    private var tight: Bool { S.walls == "tight" }

    public init(notes: [Note], duration: Double, settings: Settings) {
        ALL = notes; T = duration; S = settings
    }

    // MARK: spatial grids (LIFO deletion, as in the web version)
    @inline(__always) private func cell(_ v: Double) -> Int { Int((v / GC).rounded(.down)) }

    private func gAdd(_ g: inout [Int: [Int]], _ r: Rect, _ id: Int) {
        for i in cell(r.x0)...cell(r.x1) { for j in cell(r.y0)...cell(r.y1) { g[i * 100003 + j, default: []].append(id) } }
    }
    private func gDel(_ g: inout [Int: [Int]], _ r: Rect, _ id: Int) {
        for i in cell(r.x0)...cell(r.x1) {
            for j in cell(r.y0)...cell(r.y1) {
                let k = i * 100003 + j
                if let a = g[k], a.last == id { g[k]!.removeLast() }
            }
        }
    }
    private func gHit(_ g: [Int: [Int]], _ arr: [Block], _ r: Rect) -> Bool {
        for i in cell(r.x0)...cell(r.x1) {
            for j in cell(r.y0)...cell(r.y1) {
                if let a = g[i * 100003 + j] { for id in a where arr[id].r.hits(r) { return true } }
            }
        }
        return false
    }

    private func pegHue(_ h: Note, _ i: Int) -> Int {
        switch S.pegs {
        case "pitch": return h.hue
        case "mono": return 50
        default: return Int(jsRound(Double(i) * 137.508)) % 360
        }
    }

    private func mkActor(_ sq: Double, _ notes: [Note], _ small: Bool) -> Actor {
        let f = sq / SQ
        return Actor(sq: sq, pw: max(2.5, PW * f), ph: max(8, PH * f), notes: notes, small: small, endT: T)
    }

    // MARK: gen: depth-first search over "flip x or flip y" at each note
    private func gen(_ A: Actor, _ x0: Double, _ y0: Double, _ t0: Double, _ sx0: Double, _ sy0: Double, _ limit: Int, _ rnd: Mulberry) -> Bool {
        let sq = A.sq, pw = A.pw, ph = A.ph, NN = A.notes, n = NN.count
        var st: [GenNode] = [GenNode(x: x0, y: y0, sx: sx0, sy: sy0, tp: t0)]
        if tight { st[0].opts = [0, 1, 2, 3, 4, 5] }
        var steps = 0, d = 0
        // option code o: axis = o & 1 (0 flips x, 1 flips y), variant = o >> 1 (0 centred, 1 slid +, 2 slid -; tight mode only)
        let tight = self.tight
        let tpw = tight ? max(2.5, pw * 0.8) : pw, tph = tight ? max(6, ph * 0.55) : ph
        let slide = tight ? tph * 0.55 : 0
        func ord(_ o: [Int]) -> [Int] {
            if !tight { return rnd.next() < S.turn / 100 ? [o[1], o[0]] : o }
            let axes = rnd.next() < S.turn / 100 ? [1, 0] : [0, 1]
            let vars = rnd.next() < 0.5 ? [0, 1, 2] : [0, 2, 1]
            var out: [Int] = []
            for a in axes { for v in vars { out.append(a + 2 * v) } }
            return out
        }
        func undo(_ k: Int) {
            let nd = st[k]
            gDel(&SGm, nd.seg, nd.cid); gDel(&PGm, nd.peg, nd.pid)
            caves.removeLast(); pegs.removeLast()
        }
        while d < n {
            steps += 1
            if steps > limit { while d > 0 { d -= 1; undo(d) }; return false }
            let Q = st[d], h = NN[d], t = h.t, dt = t - Q.tp
            let ex = Q.x + Q.sx * U * dt, ey = Q.y + Q.sy * U * dt
            let seg = Rect(min(Q.x, ex) - sq, min(Q.y, ey) - sq, max(Q.x, ex) + sq, max(Q.y, ey) + sq)
            if !Q.chk { Q.chk = true; Q.segOK = !gHit(PGm, pegs, seg) }   // this flight may not run into an earlier peg
            var done = false
            if Q.segOK {
                var oi = Q.oi
                while oi < Q.opts.count && !done {
                    let o = Q.opts[oi], a = o & 1, vr = o >> 1, sg = a == 0 ? Q.sx : Q.sy
                    let off = vr == 0 ? 0.0 : (vr == 1 ? slide : -slide)
                    let peg: Rect = a == 0
                        ? Rect(sg > 0 ? ex + sq : ex - sq - tpw, ey - tph / 2 + off, sg > 0 ? ex + sq + tpw : ex - sq, ey + tph / 2 + off)
                        : Rect(ex - tph / 2 + off, sg > 0 ? ey + sq : ey - sq - tpw, ex + tph / 2 + off, sg > 0 ? ey + sq + tpw : ey - sq)
                    if gHit(SGm, caves, peg) || peg.hits(seg) { oi += 1; continue }   // a peg may not sit inside any cave already carved
                    let hue = pegHue(h, pegs.count)
                    Q.cid = caves.count; Q.pid = pegs.count; Q.seg = seg; Q.peg = peg
                    caves.append(Block(r: seg, t: t, hue: hue, sm: A.small))
                    pegs.append(Block(r: peg, t: t, hue: hue, sm: A.small))
                    gAdd(&SGm, seg, Q.cid); gAdd(&PGm, peg, Q.pid)
                    Q.oi = oi + 1; Q.a = a; Q.sg = sg; Q.hue = hue
                    let nx = GenNode(x: ex, y: ey, sx: a == 0 ? -Q.sx : Q.sx, sy: a == 1 ? -Q.sy : Q.sy, tp: t)
                    nx.opts = ord(Q.opts)
                    if st.count > d + 1 { st[d + 1] = nx } else { st.append(nx) }
                    done = true
                    oi += 1
                }
            }
            if done { d += 1 } else {
                if d == 0 { return false }
                d -= 1; undo(d)   // dead end: back up and try the other axis
            }
        }
        A.st = st
        return true
    }

    // MARK: build: main cube, helpers, events
    public func build() -> Layout? {
        U = S.speed; SQ = S.size / 2; PW = 7 * S.size / 22; PH = 26 * S.size / 22
        SEED = UInt32(truncatingIfNeeded: Int(Double(ALL.count * 7919) + jsRound(T * 1000)))
        for mul in [1.0, 1.4, 2.0, 3.0, 4.5] {
            let mg = (tight ? max(0.04, S.gap * 0.5) : S.gap) * mul   // tight walls make half the spacing workable
            caves = []; pegs = []; SGm = [:]; PGm = [:]
            var lt = -9.0
            var mn: [Note] = [], ex: [Note] = []
            for h in ALL { if h.t - lt >= mg { mn.append(h); lt = h.t } else { ex.append(h) } }
            if T - lt >= mg + 0.02 { mn.append(Note(t: T - 0.02, f: 440, hue: 200)) }   // closing hit at the loop point so the cube never has to stop
            if mn.count < 2 { continue }
            let rnd = Mulberry(seed: UInt32(truncatingIfNeeded: Int(Double(SEED) + jsRound(mul * 1000))))
            let M = mkActor(SQ, mn, false)
            let sx = rnd.next() < 0.5 ? -1.0 : 1.0, sy = rnd.next() < 0.5 ? -1.0 : 1.0   // evaluated in this order, as in JS
            if !gen(M, 0, 0, 0, sx, sy, 60000 + 400 * mn.count, rnd) { continue }
            M.pts = [PathPoint(t: 0, x: 0, y: 0)]
            for i in 0..<mn.count { M.pts.append(PathPoint(t: mn[i].t, x: M.st[i + 1].x, y: M.st[i + 1].y)) }
            let L = M.st[mn.count], e = M.pts[M.pts.count - 1], dt = max(0, T - e.t)
            let fx = L.x + L.sx * U * dt, fy = L.y + L.sy * U * dt   // keep flying to the end
            M.pts.append(PathPoint(t: T, x: fx, y: fy))
            let tail = Rect(min(L.x, fx) - SQ, min(L.y, fy) - SQ, max(L.x, fx) + SQ, max(L.y, fy) + SQ)
            gAdd(&SGm, tail, caves.count); caves.append(Block(r: tail, t: .infinity, hue: 200, sm: false))
            var actors: [Actor] = [M]

            // helpers: leftover notes are dealt out to up to S.helpers mini-cubes
            var slots: [Slot] = [], bursts: [Burst] = []
            for h in ex {
                var sl = slots.first { $0.b.notes.count < 120 && h.t - $0.last >= mg && h.t - $0.last <= 0.8 }   // a helper keeps going while the fast section lasts
                if sl == nil {
                    sl = slots.first { $0.b.notes.count >= 120 || h.t - $0.last > 0.8 }
                    if sl == nil && Double(slots.count) < S.helpers { let s = Slot(); slots.append(s); sl = s }
                    if let s = sl { s.b = Burst(); bursts.append(s.b) }
                }
                if let s = sl { s.b.notes.append(h); s.last = h.t }
            }
            for nb0 in bursts {
                var A: Actor? = nil
                let n0 = nb0.notes.count
                var counts: [Int] = []
                for c in [n0, Int((Double(n0) * 0.6).rounded(.down)), Int((Double(n0) * 0.3).rounded(.down)), min(10, n0), min(4, n0)] where c > 0 && !counts.contains(c) { counts.append(c) }   // if the whole burst won't fit, try a shorter one
                search: for cnt in counts {
                    let nb = Array(nb0.notes.prefix(cnt))
                    for lead in [0.2, 0.4] {
                        let ts = max(0, nb[0].t - lead), mm = posAt(M.pts, ts)
                        var k = 0
                        while k < 12 && A == nil {   // first try right on the main cube (it "splits off"), then pop in a little way off in open space
                            let an = rnd.next() * 6.2832
                            let rr = k != 0 ? 50 + rnd.next() * 90 : 0
                            let mp = (x: mm.x + cos(an) * rr, y: mm.y + sin(an) * rr)
                            let B = mkActor(SQ / 3, nb, true)
                            B.spawnT = ts; B.endT = nb[nb.count - 1].t + 0.3; B.mp = mp
                            var dirs: [(Double, Double)] = [(1, 1), (1, -1), (-1, 1), (-1, -1)]
                            v8Sort(&dirs) { _, _ in rnd.next() - 0.5 }
                            for (dx, dy) in dirs {
                                if gen(B, mp.x, mp.y, ts, dx, dy, 2500 + 250 * nb.count, rnd) { A = B; break }
                            }
                            k += 1
                        }
                        if A != nil { break search }
                    }
                }
                if let A {
                    A.pts = [PathPoint(t: A.spawnT, x: A.mp.x, y: A.mp.y)]
                    for (i, h) in A.notes.enumerated() { A.pts.append(PathPoint(t: h.t, x: A.st[i + 1].x, y: A.st[i + 1].y)) }
                    actors.append(A)
                }
            }

            var events: [(Int, HitEvent)] = []   // (insertion index, event): a stable sort, as Array.prototype.sort is stable
            for (ai, A) in actors.enumerated() {
                for (i, h) in A.notes.enumerated() {
                    let q = A.st[i], ex2 = A.st[i + 1].x, ey2 = A.st[i + 1].y, ax = q.a == 0
                    events.append((events.count, HitEvent(t: h.t, actor: ai, hue: q.hue,
                        cx: ax ? ex2 + q.sg * A.sq : ex2, cy: ax ? ey2 : ey2 + q.sg * A.sq,
                        nx: ax ? -q.sg : 0, ny: ax ? 0 : -q.sg, strength: h.strength, freq: h.f)))
                }
            }
            events.sort { $0.1.t != $1.1.t ? $0.1.t < $1.1.t : $0.0 < $1.0 }
            return Layout(U: U, SQ: SQ, PW: PW, PH: PH, seed: SEED, actors: actors, caves: caves, pegs: pegs, events: events.map { $0.1 })
        }
        return nil
    }
}
