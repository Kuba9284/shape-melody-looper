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
    private var halos: [String: CGGradient] = [:]
    private static let edgeLayers: [(w: Double, a: Double)] = [(34, 0.028), (18, 0.05), (10, 0.09), (4, 0.2)]

    /// Soft radial light around a cube (cached per colour); this is what makes the high glow levels cheap enough to run every frame.
    private func halo(_ key: String, _ c: UIColor) -> CGGradient {
        if let h = halos[key] { return h }
        let h = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [c.withAlphaComponent(0.6).cgColor, c.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!
        halos[key] = h
        return h
    }

    private func drawUpright(_ g: CGContext, _ img: CGImage, in r: CGRect) {
        g.saveGState()
        g.translateBy(x: r.minX, y: r.maxY); g.scaleBy(x: 1, y: -1)   // CGImage draws y-up; flip so the skin is upright in the y-down space
        g.draw(img, in: CGRect(x: 0, y: 0, width: r.width, height: r.height))
        g.restoreGState()
    }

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

    /// `t` is the song position in seconds from the audio clock; `now` is the frame timestamp; `webDPR` is min(device scale, S.res)
    /// as on the web, and is used to snap the world to whole backing pixels.
    func draw(_ g: CGContext, size: CGSize, now: Double, t: Double, paused: Bool, S: Settings, tex: Textures, webDPR: Double) {
        var dt = max(0, min(0.05, now - last)); last = now
        if paused { dt = 0 }
        let W = Double(size.width), Hh = Double(size.height)
        g.setBlendMode(.normal); g.setAlpha(1); g.setShadow(offset: .zero, blur: 0, color: nil)
        g.setFillColor(CGColor(gray: 0, alpha: 1)); g.fill(CGRect(x: 0, y: 0, width: W, height: Hh))
        guard let L = layout, let M = L.actors.first else { return }

        if t < lastT - 0.2 { reset(hard: true) }
        lastT = t
        while idx < L.events.count && L.events[idx].t <= t { fire(idx, L, S); idx += 1 }
        let p = posAt(M.pts, t), k = 1 - exp(-8 * dt)
        cam.x += (p.x - cam.x) * k; cam.y += (p.y - cam.y) * k
        let s = min(W, Hh) / (330 / S.zoom)
        // World coordinates snap to whole *device* pixels (the web rounds in CSS px, which is whole points here and made the
        // walls step 2-3 px at a time against the smoothly moving cube).
        let px = max(1, webDPR)
        func snap(_ v: Double) -> Double { jsRound(v * px) / px }
        func X(_ x: Double) -> Double { snap((x - cam.x) * s + W / 2) }
        func Y(_ y: Double) -> Double { snap((y - cam.y) * s + Hh / 2) }
        let gl = Int(S.glow.rounded())
        let th = S.theme, gf = gl <= 0 ? 0.0 : (gl == 1 ? 1.2 : (gl == 2 ? 2.0 : 3.2))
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
                for li in (gl >= 2 ? 0 : 1)..<Self.edgeLayers.count {
                    let (w, a) = Self.edgeLayers[li]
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

        // pegs (the setting can hide them, so the next hit is not given away; the walls are still there)
        for q in (S.showPegs > 0 ? L.pegs : []) {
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

        // screen flash on the main cube's hit (native-only setting)
        if S.flash > 0, M.pulse > 0.02 {
            g.saveGState(); g.setBlendMode(.plusLighter); g.setAlpha(min(1, M.pulse * 0.18 * S.flash))
            g.setFillColor(colors.hsl(Double(M.fh), 60)); g.fill(CGRect(x: 0, y: 0, width: W, height: Hh))
            g.restoreGState()
        }

        // cubes: helpers first, main cube on top
        let mainUI = Palette.cube(S.cubeColor), helperUI = S.cubeColor == "cyan" ? Palette.accent : Palette.cyan
        let trailN = S.trail >= 2 ? 10 : (S.trail >= 1 ? 5 : 0)
        for ai in stride(from: L.actors.count - 1, through: 0, by: -1) {
            let A = L.actors[ai]
            if t < A.spawnT || t > A.endT { continue }
            let q = posAt(A.pts, t)
            var sc = 1.0
            if A.small { sc = clamp(min((t - A.spawnT) / 0.15, (A.endT - t) / 0.3), 0, 1) }
            A.pulse *= exp(-7 * dt)
            let sz = 2 * A.sq * s * sc
            let cx = snap(W / 2 + (q.x - cam.x) * s), cy = snap(Hh / 2 + (q.y - cam.y) * s)
            let ui = A.small ? helperUI : mainUI, col = ui.cgColor
            let box = CGRect(x: cx - sz / 2, y: cy - sz / 2, width: sz, height: sz)

            if trailN > 0 && sz > 2 {
                g.saveGState(); g.setBlendMode(.plusLighter); g.setFillColor(col)
                for i in stride(from: trailN, through: 1, by: -1) {
                    let tt = t - Double(i) * 0.03
                    if tt < A.spawnT { continue }
                    let q2 = posAt(A.pts, tt), f = 1 - Double(i) / Double(trailN + 1), k2 = sz * (0.55 + 0.45 * f)
                    g.setAlpha(0.34 * f * f)
                    g.fill(CGRect(x: snap(W / 2 + (q2.x - cam.x) * s) - k2 / 2, y: snap(Hh / 2 + (q2.y - cam.y) * s) - k2 / 2, width: k2, height: k2))
                }
                g.restoreGState()
            }
            if gf != 0 && sz > 1 {
                let r = sz * (0.8 + 0.55 * gf) + A.pulse * sz * (1.0 + 0.5 * gf)
                g.saveGState(); g.setBlendMode(.plusLighter)
                g.setAlpha(min(1, (0.3 + A.pulse * 0.5) * (0.55 + 0.25 * gf)))
                g.drawRadialGradient(halo((A.small ? "h" : "m") + S.cubeColor, ui), startCenter: CGPoint(x: cx, y: cy), startRadius: 0,
                                     endCenter: CGPoint(x: cx, y: cy), endRadius: CGFloat(r), options: [])
                g.restoreGState()
            }

            g.saveGState()
            let blur = gf != 0 ? min(40, (8 + A.pulse * 26) * gf * (A.small ? 0.6 : 1)) : 0   // points, not backing pixels: the web's value looked faint on a phone
            g.setShadow(offset: .zero, blur: CGFloat(blur), color: A.pulse > 0.05 ? Palette.hsl(Double(A.fh), 1, 0.6) : col)
            g.setStrokeColor(col)
            // native tweak: the outline keeps its width on a hit (the web thickens it by up to 4x); with fast songs that read as the cube shaking. The hit shows as light only.
            g.setLineWidth(max(1, s * (A.small ? 0.9 : 1.2) * max(0.3, sc)))
            let showOutline = S.outline > 0
            if S.cube != "outline" || !showOutline {   // with the outline off, the "outline" style falls back to a glass fill so the cube stays visible
                g.setFillColor(S.cube == "solid" ? col : ui.withAlphaComponent(0.28).cgColor)
                g.fill(box)
            }
            if let skin = A.small ? tex.cubeHelper : tex.cubeMain, sz > 2 {
                g.saveGState()
                g.setShadow(offset: .zero, blur: 0, color: nil); g.clip(to: box)
                g.interpolationQuality = .medium; g.setAlpha(S.cubeTex == "custom" ? 0.96 : 1)
                drawUpright(g, skin, in: box)
                g.restoreGState()
            }
            if A.pulse > 0.05 { g.setFillColor(Palette.rgb(255, 245, 170, A.pulse * 0.6)); g.fill(box) }
            if showOutline {
                g.stroke(box)
                if gf != 0 { g.stroke(box) }
                if gl >= 3 { g.stroke(box) }
            }
            g.restoreGState()
        }

        let fa = max(clamp(1 - t / 0.15, 0, 1), clamp(1 - (duration - t) / 0.15, 0, 1))
        if fa > 0 { g.setFillColor(CGColor(gray: 0, alpha: fa)); g.fill(CGRect(x: 0, y: 0, width: W, height: Hh)) }
    }
}
