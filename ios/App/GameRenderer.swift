import UIKit
import SMLCore

/// Port of the web `frame()`, `fire()` and `reset()`. Everything is drawn in points (UIKit y-down, same as Canvas 2D),
/// one world unit = `s` points, with the camera following the main cube. Draw order matches the web exactly:
/// wall -> wall pattern -> edge glow -> caves -> floor -> pegs -> particles -> cubes -> loop fade.
@MainActor
final class GameRenderer {
    struct Particle { var x, y, vx, vy, s, age, life, hue: Double; var a = 0.0; var z = 1.0 }

    var layout: SMLCore.Layout?
    var duration: Double = 0
    var onHit: ((HitEvent, Bool) -> Void)?   // (event, isHelper) -> haptics

    private var parts: [Particle] = []
    private var idx = 0
    private var lastT = 0.0
    private var cam = (x: 0.0, y: 0.0)
    private var last = CACurrentMediaTime()
    private let colors = ColorCache()
    private var vc: [(c: Block, r: CGRect)] = []

    /// `skipPast`: when swapping the layout mid-song (settings changed while playing), events already behind the
    /// playhead are skipped silently instead of re-firing.
    func setLayout(_ L: Layout?, duration: Double, skipPast: Double? = nil) {
        layout = L; self.duration = duration
        reset(hard: skipPast == nil)
        if let skipPast, let L {
            idx = L.events.firstIndex { $0.t > skipPast } ?? L.events.count
            lastT = skipPast
        }
    }

    func reset(hard: Bool) {
        parts.removeAll(keepingCapacity: true); idx = 0; lastT = 0
        layout?.actors.forEach { $0.pulse = 0 }
        if hard { cam = (0, 0) }
    }

    private func gauss() -> Double { (Double.random(in: 0..<1) + Double.random(in: 0..<1) + Double.random(in: 0..<1) - 1.5) * 1.6 }

    private func fire(_ i: Int, _ L: SMLCore.Layout, _ S: Settings) {
        let e = L.events[i], A = L.actors[e.actor], sc = A.small ? 0.45 : 1.0
        let n = Int(jsRound((90 + Double.random(in: 0..<1) * 90) * S.parts * (A.small ? 0.35 : 1)))
        A.pulse = 1; A.fh = e.hue
        for _ in 0..<max(0, n) {
            let sp = (40 + Double.random(in: 0..<1) * 90) * sc + 10
            parts.append(Particle(
                x: e.cx + e.nx * 4 + gauss() * 9 * sc, y: e.cy + e.ny * 4 + gauss() * 9 * sc,
                vx: e.nx * sp + gauss() * 28 * sc, vy: e.ny * sp + gauss() * 28 * sc,
                s: (2.5 + Double.random(in: 0..<1) * 2.5) * (A.small ? 0.6 : 1), age: 0, life: 1.6 + Double.random(in: 0..<1) * 1.4,
                hue: Double(e.hue) + (Double.random(in: 0..<1) - 0.5) * 10))
        }
        if parts.count > 4500 { parts.removeFirst(parts.count - 4500) }
        onHit?(e, A.small)
    }

    private func fillTiled(_ g: CGContext, _ img: CGImage, tile: CGFloat, ox: Double, oy: Double, scale: Double) {
        g.saveGState()
        g.translateBy(x: ox, y: oy); g.scaleBy(x: scale, y: scale)
        g.translateBy(x: 0, y: tile); g.scaleBy(x: 1, y: -1)   // CGImage draws y-up; flip so the tile is upright in the y-down space
        g.draw(img, in: CGRect(x: 0, y: 0, width: tile, height: tile), byTiling: true)
        g.restoreGState()
    }

    /// `t` is the song position in seconds from the audio clock; `webDPR` is min(device scale, S.res) as on the web
    /// (shadow blur is specified in backing pixels there, so it is divided by it to get points here).
    func draw(_ g: CGContext, size: CGSize, now: Double, t: Double, paused: Bool, S: Settings, tex: Textures, webDPR: Double) {
        var dt = min(0.05, now - last); last = now
        if paused { dt = 0 }
        let W = Double(size.width), Hh = Double(size.height)
        g.setBlendMode(.normal); g.setAlpha(1); g.setShadow(offset: .zero, blur: 0, color: nil)
        g.setFillColor(CGColor(gray: 0, alpha: 1)); g.fill(CGRect(x: 0, y: 0, width: W, height: Hh))
        guard let L = layout, let M = L.actors.first else { return }

        if t < lastT - 0.2 { reset(hard: true) }
        lastT = t
        while idx < L.events.count && L.events[idx].t <= t { fire(idx, L, S); idx += 1 }
        let p = posAt(M.pts, t), k = 1 - exp(-16 * dt)
        cam.x += (p.x - cam.x) * k; cam.y += (p.y - cam.y) * k
        let s = min(W, Hh) / (330 / S.zoom)
        func X(_ x: Double) -> Double { jsRound((x - cam.x) * s + W / 2) }
        func Y(_ y: Double) -> Double { jsRound((y - cam.y) * s + Hh / 2) }
        let th = S.theme, gf = S.glow == 0 ? 0.0 : (S.glow == 2 ? 2.35 : 1.0)
        let ox = W / 2 - cam.x * s, oy = Hh / 2 - cam.y * s

        // solid wall everywhere (with texture)
        g.setFillColor(Palette.hex(th.wall).cgColor); g.fill(CGRect(x: 0, y: 0, width: W, height: Hh))
        if let img = tex.wall { fillTiled(g, img, tile: tex.wallTile, ox: ox, oy: oy, scale: s * 0.5) }

        vc.removeAll(keepingCapacity: true)
        for c in L.caves {
            let x0 = X(c.r.x0), y0 = Y(c.r.y0), x1 = X(c.r.x1), y1 = Y(c.r.y1)
            if x1 < -60 || y1 < -60 || x0 > W + 60 || y0 > Hh + 60 { continue }
            vc.append((c, CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)))
        }

        // glow along the wall edges, drawn before the cave so the cave covers the inner half
        if gf != 0 {
            g.setBlendMode(.plusLighter)
            for (c, r) in vc {
                let lit = t >= c.t, fl = lit ? exp(-4 * (t - c.t)) : 0.0
                g.setStrokeColor(lit ? Palette.hsl(Double(c.hue), 1, 0.6) : Palette.hex(th.edge).cgColor)
                let z = c.sm ? 0.5 : 1.0
                for (w, a) in [(18.0, 0.05), (10.0, 0.09), (4.0, 0.2)] {
                    g.setAlpha(min(1, (a * (lit ? 1.8 : 1) + fl * a * 5) * gf))
                    g.setLineWidth(w * s * z)
                    g.stroke(r)
                }
            }
            g.setBlendMode(.normal)
        }
        g.setAlpha(1); g.setFillColor(CGColor(gray: 0, alpha: 1))
        for (_, r) in vc { g.fill(r) }
        if let img = tex.floor, !vc.isEmpty {
            g.saveGState()
            for (_, r) in vc { g.addRect(r) }
            g.clip()
            fillTiled(g, img, tile: 128, ox: ox, oy: oy, scale: s * 0.5)
            g.restoreGState()
        }

        // pegs
        for q in L.pegs {
            let x0 = X(q.r.x0), y0 = Y(q.r.y0), x1 = X(q.r.x1), y1 = Y(q.r.y1)
            if x1 < -30 || y1 < -30 || x0 > W + 30 || y0 > Hh + 30 { continue }
            let lit = t >= q.t, fl = lit ? exp(-5 * (t - q.t)) : 0.0
            let ww = max(2, x1 - x0), hh = max(2, y1 - y0)
            if gf != 0 {
                g.setBlendMode(.plusLighter); g.setFillColor(Palette.hsl(Double(q.hue), 1, 0.55))
                for k2 in stride(from: 3, through: 1, by: -1) {
                    g.setAlpha(min(1, ((lit ? 0.12 : 0.07) + fl * 0.1) * gf))
                    let e = Double(k2) * 4 * s * (q.sm ? 0.5 : 1)
                    g.fill(CGRect(x: x0 - e, y: y0 - e, width: ww + 2 * e, height: hh + 2 * e))
                }
                g.setBlendMode(.normal)
            }
            g.setAlpha(1); g.setFillColor(colors.hsl(Double(q.hue), lit ? 62 + fl * 25 : 46))
            g.fill(CGRect(x: x0, y: y0, width: ww, height: hh))
        }

        // particles
        var i = parts.count - 1
        while i >= 0 {
            parts[i].age += dt
            if parts[i].age >= parts[i].life { parts[i] = parts[parts.count - 1]; parts.removeLast(); i -= 1; continue }
            let d = exp(-3 * dt)
            parts[i].vx *= d; parts[i].vy *= d
            parts[i].x += parts[i].vx * dt; parts[i].y += parts[i].vy * dt
            parts[i].a = pow(1 - parts[i].age / parts[i].life, 0.8)
            parts[i].z = max(1, jsRound(parts[i].s * s))
            i -= 1
        }
        if gf != 0 {
            g.setBlendMode(.plusLighter)
            for q in parts {
                g.setAlpha(q.a * 0.13 * gf); g.setFillColor(colors.hsl(q.hue, 55))
                g.fill(CGRect(x: X(q.x) - q.z, y: Y(q.y) - q.z, width: q.z * 3, height: q.z * 3))
            }
            g.setBlendMode(.normal)
        }
        for q in parts {
            g.setAlpha(q.a); g.setFillColor(colors.hsl(q.hue, 50 + 16 * max(0, 1 - q.age * 5)))
            g.fill(CGRect(x: X(q.x), y: Y(q.y), width: q.z, height: q.z))
        }
        g.setAlpha(1)

        // cubes: helpers first, main cube on top
        for ai in stride(from: L.actors.count - 1, through: 0, by: -1) {
            let A = L.actors[ai]
            if t < A.spawnT || t > A.endT { continue }
            let q = posAt(A.pts, t)
            var sc = 1.0
            if A.small { sc = clamp(min((t - A.spawnT) / 0.15, (A.endT - t) / 0.3), 0, 1) }
            A.pulse *= exp(-7 * dt)
            let sz = 2 * A.sq * s * sc, cx = W / 2 + (q.x - cam.x) * s, cy = Hh / 2 + (q.y - cam.y) * s
            let col: CGColor = A.small ? Palette.cyan.cgColor : Palette.accent.cgColor
            let box = CGRect(x: cx - sz / 2, y: cy - sz / 2, width: sz, height: sz)
            g.saveGState()
            let blur = gf != 0 ? (14 + A.pulse * 40) * gf * S.cubeGlow * (A.small ? 0.6 : 1) / webDPR : 0
            g.setShadow(offset: .zero, blur: CGFloat(blur), color: A.pulse > 0.05 ? Palette.hsl(Double(A.fh), 1, 0.6) : col)
            g.setStrokeColor(col)
            // Keep cube geometry stable during travel and impacts; pulse affects light, never the outline size.
            g.setLineWidth(max(1, s * (A.small ? 0.9 : 1.2) * max(0.3, sc)))
            if S.cube != "outline" {
                g.setFillColor(S.cube == "solid" ? col : (A.small ? Palette.rgb(124, 249, 255, 0.28) : Palette.rgb(255, 229, 59, 0.28)))
                g.fill(box)
            }
            // Native cube surface patterns; clipped to the cube so they never spill into the scene.
            if S.cubeTex != "plain" {
                g.saveGState()
                g.clip(to: box)
                g.setBlendMode(.plusLighter)
                g.setStrokeColor(col)
                g.setFillColor(col)
                g.setAlpha(S.cubeTex == "holo" ? 0.62 : 0.42)
                let step = max(5, sz / 4)
                switch S.cubeTex {
                case "grid":
                    let path = CGMutablePath()
                    var x = box.minX + step
                    while x < box.maxX { path.move(to: CGPoint(x: x, y: box.minY)); path.addLine(to: CGPoint(x: x, y: box.maxY)); x += step }
                    var y = box.minY + step
                    while y < box.maxY { path.move(to: CGPoint(x: box.minX, y: y)); path.addLine(to: CGPoint(x: box.maxX, y: y)); y += step }
                    g.setLineWidth(max(0.7, sz * 0.018)); g.addPath(path); g.strokePath()
                case "stripes", "metal":
                    let path = CGMutablePath()
                    let spacing = S.cubeTex == "metal" ? step * 0.7 : step
                    var x = box.minX - sz
                    while x < box.maxX + sz { path.move(to: CGPoint(x: x, y: box.maxY)); path.addLine(to: CGPoint(x: x + sz, y: box.minY)); x += spacing }
                    g.setLineWidth(S.cubeTex == "metal" ? max(1, sz * 0.045) : max(0.8, sz * 0.025))
                    g.addPath(path); g.strokePath()
                case "dots":
                    let radius = max(1, sz * 0.035)
                    var x = box.minX + step / 2
                    while x < box.maxX { var y = box.minY + step / 2
                        while y < box.maxY { g.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)); y += step }
                        x += step
                    }
                default: // holographic scanlines
                    let path = CGMutablePath()
                    var y = box.minY + step * 0.5
                    while y < box.maxY { path.move(to: CGPoint(x: box.minX, y: y)); path.addLine(to: CGPoint(x: box.maxX, y: y)); y += max(3, step * 0.55) }
                    g.setLineWidth(max(0.8, sz * 0.025)); g.addPath(path); g.strokePath()
                    g.setAlpha(0.22)
                    g.fillEllipse(in: CGRect(x: box.minX + sz * 0.12, y: box.minY + sz * 0.12, width: sz * 0.76, height: sz * 0.76))
                }
                g.restoreGState()
            }
            if A.pulse > 0.05 { g.setFillColor(Palette.rgb(255, 245, 170, A.pulse * 0.6)); g.fill(box) }
            g.stroke(box)
            if gf != 0 { g.stroke(box) }
            g.restoreGState()
        }

        let fa = max(clamp(1 - t / 0.15, 0, 1), clamp(1 - (duration - t) / 0.15, 0, 1))
        if fa > 0 { g.setFillColor(CGColor(gray: 0, alpha: fa)); g.fill(CGRect(x: 0, y: 0, width: W, height: Hh)) }
    }
}
