import UIKit
import SMLCore

/// Colour helpers matching the web version's `hsl(...)` strings, `shade()` and theme hex colours.
enum Palette {
    static let accent = UIColor(red: 1, green: 0.898, blue: 0.231, alpha: 1)        // #ffe53b
    static let cyan = UIColor(red: 0.486, green: 0.976, blue: 1, alpha: 1)          // #7cf9ff (helper cubes)
    /// Main-cube colours for the "Cube > Color" setting. Helper mini-cubes stay cyan unless the main cube is cyan.
    static func cube(_ name: String) -> UIColor {
        switch name {
        case "cyan": return cyan
        case "pink": return UIColor(red: 1, green: 0.373, blue: 0.824, alpha: 1)     // #ff5fd2
        case "green": return UIColor(red: 0.365, green: 1, blue: 0.541, alpha: 1)    // #5dff8a
        case "orange": return UIColor(red: 1, green: 0.604, blue: 0.18, alpha: 1)    // #ff9a2e
        case "white": return UIColor(white: 1, alpha: 1)
        default: return accent
        }
    }

    /// `c` mixed `f` of the way towards white, with the given alpha.
    static func lighten(_ c: UIColor, _ f: CGFloat, alpha: CGFloat = 1) -> CGColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        return CGColor(red: r + (1 - r) * f, green: g + (1 - g) * f, blue: b + (1 - b) * f, alpha: alpha)
    }

    static let bg = UIColor(red: 5 / 255, green: 6 / 255, blue: 10 / 255, alpha: 1) // --bg #05060a
    static let dim = UIColor(red: 139 / 255, green: 144 / 255, blue: 160 / 255, alpha: 1) // --dim #8b90a0

    static func hex(_ s: String, alpha: CGFloat = 1) -> UIColor {
        let n = UInt32(s.dropFirst(), radix: 16) ?? 0
        return UIColor(red: CGFloat((n >> 16) & 255) / 255, green: CGFloat((n >> 8) & 255) / 255, blue: CGFloat(n & 255) / 255, alpha: alpha)
    }

    static func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor {
        CGColor(red: r / 255, green: g / 255, blue: b / 255, alpha: a)
    }

    /// CSS hsl(h, s, l): h in degrees (any value, wraps), s and l in 0...1.
    static func hsl(_ h: Double, _ s: Double, _ l: Double, _ a: Double = 1) -> CGColor {
        let hh = (h.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 360
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s, p = 2 * l - q
        func f(_ t0: Double) -> Double {
            var t = t0
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1.0 / 6 { return p + (q - p) * 6 * t }
            if t < 0.5 { return q }
            if t < 2.0 / 3 { return p + (q - p) * (2.0 / 3 - t) * 6 }
            return p
        }
        return CGColor(red: f(hh + 1.0 / 3), green: f(hh), blue: f(hh - 1.0 / 3), alpha: a)
    }

    /// Web `shade(hex, a)`: lighten (a > 0) or darken (a < 0) each channel toward white/black by |a|, rounded.
    static func shade(_ hex: String, _ a: Double) -> CGColor {
        let n = Int(UInt32(hex.dropFirst(), radix: 16) ?? 0)
        let r = Double(n >> 16), g = Double((n >> 8) & 255), b = Double(n & 255)
        let f = a < 0 ? 0.0 : 255.0, p = abs(a)
        func m(_ v: Double) -> Double { jsRound((f - v) * p + v) }
        return rgb(m(r), m(g), m(b))
    }
}

/// Caches hsl colours by whole degree / whole percent lightness so the per-particle draw path doesn't allocate.
/// (The web passes fractional values; a 1-degree / 1-percent step is visually identical.)
final class ColorCache {
    private var map: [Int: CGColor] = [:]
    func hsl(_ h: Double, _ l: Double) -> CGColor {
        let hi = ((Int(h.rounded()) % 360) + 360) % 360, li = Int(l.rounded())
        let key = hi * 1000 + li
        if let c = map[key] { return c }
        let c = Palette.hsl(Double(hi), 1, Double(li) / 100)
        map[key] = c
        return c
    }
}
