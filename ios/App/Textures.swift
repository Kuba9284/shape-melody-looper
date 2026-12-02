import UIKit
import SMLCore

/// Procedural wall / floor tiles, ported from the web `wallTile`, `floorTile`, `customTile`, `refreshTex`.
/// The same seeds (11 for walls, 5 for floors) and the same draw order are used, so the generated look matches.
/// Tiles are drawn with UIGraphicsImageRenderer, whose context is y-down like Canvas 2D, so the drawing code ports 1:1.
final class Textures {
    var wall: CGImage?
    var wallTile: CGFloat = 128      // pixels per tile (128, or 256 for the custom image)
    var floor: CGImage?

    private static func render(_ size: CGFloat, opaque: Bool, _ body: (CGContext) -> Void) -> CGImage? {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1; f.opaque = opaque
        return UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: f).image { body($0.cgContext) }.cgImage
    }

    // MARK: wall

    static func makeWallTile(_ kind: String, base: String) -> CGImage? {
        let r = Mulberry(seed: 11)
        let full = CGRect(x: 0, y: 0, width: 128, height: 128)
        return render(128, opaque: true) { x in
            x.setFillColor(Palette.hex(base).cgColor); x.fill(full)
            switch kind {
            case "bricks":
                x.setFillColor(Palette.shade(base, -0.5)); x.fill(full)
                for row in 0..<4 {
                    for col in -1..<3 {
                        x.setFillColor(Palette.shade(base, (r.next() - 0.5) * 0.22))
                        x.fill(CGRect(x: col * 64 + (row % 2) * 32 + 2, y: row * 32 + 2, width: 60, height: 28))
                    }
                }
            case "tiles":
                for i in 0..<2 {
                    for j in 0..<2 {
                        let px = CGFloat(i * 64), py = CGFloat(j * 64)
                        x.setFillColor(Palette.shade(base, (r.next() - 0.5) * 0.12)); x.fill(CGRect(x: px + 2, y: py + 2, width: 60, height: 60))
                        x.setFillColor(Palette.shade(base, 0.35))
                        x.fill(CGRect(x: px + 2, y: py + 2, width: 60, height: 3)); x.fill(CGRect(x: px + 2, y: py + 2, width: 3, height: 60))
                        x.setFillColor(Palette.shade(base, -0.4))
                        x.fill(CGRect(x: px + 2, y: py + 59, width: 60, height: 3)); x.fill(CGRect(x: px + 59, y: py + 2, width: 3, height: 60))
                    }
                }
            case "dots":
                x.setFillColor(Palette.shade(base, 0.32))
                for i in 0..<4 { for j in 0..<4 {
                    let cx = CGFloat(i * 32 + 8 + (j % 2) * 16), cy = CGFloat(j * 32 + 16)
                    x.fillEllipse(in: CGRect(x: cx - 6, y: cy - 6, width: 12, height: 12))
                } }
            case "stripes":
                x.setStrokeColor(Palette.shade(base, 0.22)); x.setLineWidth(18)
                for k in -2...4 {
                    x.move(to: CGPoint(x: k * 64 - 4, y: 132)); x.addLine(to: CGPoint(x: k * 64 + 132, y: -4)); x.strokePath()
                }
            case "stone":
                let cs = CGColorSpaceCreateDeviceRGB()
                let grad = CGGradient(colorsSpace: cs, colors: [Palette.rgb(0, 0, 0, 0.12), Palette.rgb(0, 0, 0, 0)] as CFArray, locations: [0, 1])!
                for _ in 0..<7 {
                    let x0 = r.next() * 128, y0 = r.next() * 128, x1 = r.next() * 128, y1 = r.next() * 128   // argument order as in createRadialGradient
                    x.saveGState(); x.clip(to: full)
                    x.drawRadialGradient(grad, startCenter: CGPoint(x: x0, y: y0), startRadius: 2, endCenter: CGPoint(x: x1, y: y1), endRadius: 30,
                                         options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                    x.restoreGState()
                }
                for _ in 0..<520 {
                    x.setFillColor(Palette.shade(base, (r.next() - 0.5) * 0.4))
                    let px = Int(r.next() * 128), py = Int(r.next() * 128), w = 1 + Int(r.next() * 3), h = 1 + Int(r.next() * 3)
                    x.fill(CGRect(x: px, y: py, width: w, height: h))
                }
            default: break
            }
        }
    }

    // MARK: floor (transparent, drawn over black and clipped to the caves)

    static func makeFloorTile(_ kind: String) -> CGImage? {
        let r = Mulberry(seed: 5)
        return render(128, opaque: false) { x in
            switch kind {
            case "grid":
                x.setStrokeColor(Palette.rgb(255, 255, 255, 0.11)); x.setLineWidth(1.5)
                for k in [0.0, 64.0] {
                    x.move(to: CGPoint(x: k + 0.5, y: 0)); x.addLine(to: CGPoint(x: k + 0.5, y: 128))
                    x.move(to: CGPoint(x: 0, y: k + 0.5)); x.addLine(to: CGPoint(x: 128, y: k + 0.5))
                }
                x.strokePath()
            case "dots":
                x.setFillColor(Palette.rgb(255, 255, 255, 0.2))
                for i in 0..<4 { for j in 0..<4 {
                    x.fillEllipse(in: CGRect(x: CGFloat(i * 32 + 16) - 2, y: CGFloat(j * 32 + 16) - 2, width: 4, height: 4))
                } }
            case "stars":
                for i in 0..<26 {
                    x.setFillColor(i % 5 != 0 ? Palette.rgb(255, 255, 255, 0.25 + r.next() * 0.65) : Palette.hsl(r.next() * 360, 1, 0.75, 0.8))
                    let cx = r.next() * 128, cy = r.next() * 128, rad = 0.5 + r.next() * 1.4
                    x.fillEllipse(in: CGRect(x: cx - rad, y: cy - rad, width: rad * 2, height: rad * 2))
                }
            default: break
            }
        }
    }

    // MARK: custom image: centre-cropped square, mirrored 2x2 so seams disappear, tinted 35% with the wall colour

    static func makeCustomTile(_ image: UIImage, wallHex: String) -> CGImage? {
        guard let cg = image.cgImage else { return nil }
        let m = min(cg.width, cg.height)
        guard let crop = cg.cropping(to: CGRect(x: (cg.width - m) / 2, y: (cg.height - m) / 2, width: m, height: m)) else { return nil }
        let ui = UIImage(cgImage: crop)
        return render(256, opaque: true) { x in
            for i in 0..<2 { for j in 0..<2 {
                x.saveGState()
                x.translateBy(x: i != 0 ? 256 : 0, y: j != 0 ? 256 : 0)
                x.scaleBy(x: i != 0 ? -1 : 1, y: j != 0 ? -1 : 1)
                ui.draw(in: CGRect(x: 0, y: 0, width: 128, height: 128))
                x.restoreGState()
            } }
            x.setBlendMode(.multiply); x.setAlpha(0.35)
            x.setFillColor(Palette.hex(wallHex).cgColor); x.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
        }
    }

    // MARK: cube skins (native-only): a 128x128 transparent tile stretched over the whole cube, so it scales with Cube size

    static func makeCubeTile(_ kind: String, color: UIColor) -> CGImage? {
        let light = { (a: CGFloat) in Palette.lighten(color, 0.55, alpha: a) }
        let dark = CGColor(gray: 0, alpha: 0.32)
        let r = Mulberry(seed: 3)
        return render(128, opaque: false) { x in
            switch kind {
            case "grid":
                x.setStrokeColor(light(0.9)); x.setLineWidth(6)
                for k in 0...4 {
                    let p = CGFloat(k * 32)
                    x.move(to: CGPoint(x: p, y: 0)); x.addLine(to: CGPoint(x: p, y: 128))
                    x.move(to: CGPoint(x: 0, y: p)); x.addLine(to: CGPoint(x: 128, y: p))
                }
                x.strokePath()
            case "stripes":
                x.setStrokeColor(light(0.85)); x.setLineWidth(15)
                for k in -4...5 {
                    x.move(to: CGPoint(x: k * 32, y: 128)); x.addLine(to: CGPoint(x: k * 32 + 128, y: 0))
                }
                x.strokePath()
            case "checker":
                for i in 0..<4 { for j in 0..<4 {
                    x.setFillColor((i + j) % 2 == 0 ? light(0.9) : dark)
                    x.fill(CGRect(x: i * 32, y: j * 32, width: 32, height: 32))
                } }
            case "dots":
                x.setFillColor(light(0.95))
                for i in 0..<4 { for j in 0..<4 {
                    x.fillEllipse(in: CGRect(x: CGFloat(i * 32 + 7), y: CGFloat(j * 32 + 7), width: 18, height: 18))
                } }
            case "bricks":
                for row in 0..<4 {
                    for col in -1..<3 {
                        x.setFillColor(light(0.55 + CGFloat(r.next()) * 0.35))
                        x.fill(CGRect(x: col * 64 + (row % 2) * 32 + 3, y: row * 32 + 3, width: 58, height: 26))
                    }
                }
            case "carbon":
                for i in 0..<8 { for j in 0..<8 {
                    x.setFillColor((i + j) % 2 == 0 ? dark : light(0.35))
                    x.fill(CGRect(x: i * 16, y: j * 16, width: 16, height: 16))
                } }
            case "stars":
                for _ in 0..<22 {
                    x.setFillColor(CGColor(gray: 1, alpha: 0.35 + CGFloat(r.next()) * 0.6))
                    let cx = r.next() * 128, cy = r.next() * 128, rad = 2 + r.next() * 5
                    x.fillEllipse(in: CGRect(x: cx - rad, y: cy - rad, width: rad * 2, height: rad * 2))
                }
            case "gradient":
                let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [light(0.95), Palette.lighten(color, 0, alpha: 0.1)] as CFArray, locations: [0, 1])!
                x.drawLinearGradient(g, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 128, y: 128), options: [])
            case "rainbow":
                let cols = (0...6).map { Palette.hsl(Double($0) * 60, 1, 0.6, 0.9) }
                let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cols as CFArray, locations: (0...6).map { CGFloat($0) / 6 })!
                x.drawLinearGradient(g, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 128, y: 128), options: [])
            default: break
            }
        }
    }

    static func makeCustomCubeTile(_ image: UIImage) -> CGImage? {
        guard let cg = image.cgImage else { return nil }
        let m = min(cg.width, cg.height)
        guard let crop = cg.cropping(to: CGRect(x: (cg.width - m) / 2, y: (cg.height - m) / 2, width: m, height: m)) else { return nil }
        let ui = UIImage(cgImage: crop)
        return render(128, opaque: false) { _ in ui.draw(in: CGRect(x: 0, y: 0, width: 128, height: 128)) }
    }

    /// Skins for the main cube and for the helper mini-cubes (each tinted with its own colour).
    var cubeMain: CGImage?
    var cubeHelper: CGImage?

    func refreshCube(_ S: Settings, custom: UIImage?) {
        cubeMain = nil; cubeHelper = nil
        if S.cubeTex == "plain" { return }
        if S.cubeTex == "custom" {
            if let custom { cubeMain = Textures.makeCustomCubeTile(custom); cubeHelper = cubeMain }
            return
        }
        cubeMain = Textures.makeCubeTile(S.cubeTex, color: Palette.cube(S.cubeColor))
        cubeHelper = Textures.makeCubeTile(S.cubeTex, color: Palette.cube(S.cubeColor) == Palette.cyan ? Palette.accent : Palette.cyan)
    }

    /// Web `refreshTex()`: rebuild patterns whenever wall colour, wall texture, floor texture or the custom image changes.
    func refresh(_ S: Settings, custom: UIImage?) {
        let th = S.theme
        wall = nil; floor = nil; wallTile = 128
        if S.wallTex == "custom" {
            if let custom { wall = Textures.makeCustomTile(custom, wallHex: th.wall); wallTile = 256 }
        } else if S.wallTex != "plain" {
            wall = Textures.makeWallTile(S.wallTex, base: th.wall)
        }
        if S.floorTex != "black" { floor = Textures.makeFloorTile(S.floorTex) }
    }
}
