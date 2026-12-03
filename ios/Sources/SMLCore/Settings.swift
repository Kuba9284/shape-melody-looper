import Foundation

/// Same keys, defaults and ranges as the web `DEF` / `CFG`, so settings JSON can move between the two (plan section 14).
/// Decoding merges over defaults, so old or partial saves keep working (web: `Object.assign(S, saved)`).
public struct Settings: Codable, Equatable {
    public var speed = 250.0, size = 22.0, helpers = 2.0, gap = 0.1, turn = 18.0, sens = 0.5
    public var zoom = 1.0, glow = 2.0, parts = 1.0   // native default glow is High (web default 1); levels are Off/Low/High/Ultra
    public var wall = "blue", pegs = "rainbow", frame = "fill"
    public var res = 2.0, vol = 1.0
    public var inst = ""
    public var wallTex = "plain", floorTex = "black", cube = "outline"
    /// Native-only: haptics level (0 off, 0.5 light, 1 on) and audio/visual latency offset in milliseconds.
    public var haptics = 1.0, latency = 0.0
    /// Native-only look settings (they never touch the layout): cube texture and colour, afterimage trail length (0 off, 1 short,
    /// 2 long) and the screen flash on each hit (0 off, 0.5 subtle, 1 strong).
    public var cubeTex = "plain", cubeColor = "yellow", trail = 0.0, flash = 0.5
    /// Native-only: `outline` 1 shows the cube outline, 0 hides it; `showPegs` 1 draws the pegs, 0 hides them (no hint of where the
    /// next hit is); `walls` is "tight" (free-standing small walls, tighter note spacing) or "classic" (web layout, used by the parity
    /// tests); `detect` is "improved" or "classic" (the web detector).
    public var outline = 1.0, showPegs = 1.0
    public var walls = "tight", detect = "improved"
    public init() {}

    enum CodingKeys: String, CodingKey {
        case speed, size, helpers, gap, turn, sens, zoom, glow, parts, wall, pegs, frame, res, vol, inst, wallTex, floorTex, cube, haptics, latency, cubeTex, cubeColor, trail, flash, outline, showPegs, walls, detect
    }

    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func num(_ k: CodingKeys, _ v: inout Double) { if let x = try? c.decodeIfPresent(Double.self, forKey: k) { v = x } }
        func str(_ k: CodingKeys, _ v: inout String) { if let x = try? c.decodeIfPresent(String.self, forKey: k) { v = x } }
        num(.speed, &speed); num(.size, &size); num(.helpers, &helpers); num(.gap, &gap); num(.turn, &turn); num(.sens, &sens)
        num(.zoom, &zoom); num(.glow, &glow); num(.parts, &parts); num(.res, &res); num(.vol, &vol); num(.haptics, &haptics); num(.latency, &latency); num(.trail, &trail); num(.flash, &flash); num(.outline, &outline); num(.showPegs, &showPegs)
        str(.wall, &wall); str(.pegs, &pegs); str(.frame, &frame); str(.inst, &inst)
        str(.wallTex, &wallTex); str(.floorTex, &floorTex); str(.cube, &cube); str(.cubeTex, &cubeTex); str(.cubeColor, &cubeColor); str(.walls, &walls); str(.detect, &detect)
    }

    public var theme: Theme { Theme.all[wall] ?? Theme.all["blue"]! }
}

/// `TH` in the web version: [wall color, edge glow color].
public struct Theme {
    public let wall: String, edge: String
    public static let all: [String: Theme] = [
        "blue": Theme(wall: "#0a3fe0", edge: "#3f7bff"),
        "purple": Theme(wall: "#4a1fc9", edge: "#a07bff"),
        "green": Theme(wall: "#0b8a45", edge: "#3fe08a"),
        "red": Theme(wall: "#b81d2a", edge: "#ff6b6b"),
        "dark": Theme(wall: "#1c1c24", edge: "#6a6a80"),
    ]
}

public enum SettingValue: Equatable {
    case number(Double), string(String)
}

/// Declarative description of the settings UI: a 1:1 copy of the web `CFG` array (minus the YouTube section,
/// which is not shipped in the native build; the `inst` key is still read and written for settings import/export).
public enum SettingRow {
    case section(String)
    case range(key: String, label: String, min: Double, max: Double, step: Double, rebuilds: Bool, format: (Double) -> String)
    case options(key: String, label: String, options: [(String, SettingValue)], rebuilds: Bool)
    case customImage(key: String, label: String)
}

public enum SettingsSchema {
    static func n(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(v) }
    static func pct(_ v: Double) -> String { String(Int(jsRound(v * 100))) + "%" }

    public static let rows: [SettingRow] = [
        .section("Gameplay"),
        .range(key: "speed", label: "Cube speed", min: 120, max: 420, step: 10, rebuilds: true, format: n),
        .range(key: "size", label: "Cube size", min: 14, max: 40, step: 2, rebuilds: true, format: n),
        .range(key: "helpers", label: "Helper mini-cubes (for fast songs)", min: 0, max: 4, step: 1, rebuilds: true, format: { $0 != 0 ? n($0) : "Off" }),
        .options(key: "walls", label: "Walls", options: [("Free-standing (tighter)", .string("tight")), ("Classic", .string("classic"))], rebuilds: true),
        .options(key: "detect", label: "Note detection", options: [("Improved", .string("improved")), ("Classic", .string("classic"))], rebuilds: true),
        .range(key: "gap", label: "Minimum note spacing", min: 0.06, max: 0.3, step: 0.01, rebuilds: true, format: { String(Int(jsRound($0 * 1000))) + " ms" }),
        .range(key: "turn", label: "Direction changes", min: 0, max: 60, step: 1, rebuilds: true, format: { n($0) + "%" }),
        .range(key: "sens", label: "Note sensitivity", min: 0, max: 1, step: 0.01, rebuilds: true, format: pct),
        .section("Look"),
        .range(key: "zoom", label: "Zoom", min: 0.6, max: 2, step: 0.05, rebuilds: false, format: pct),
        .options(key: "wall", label: "Wall color", options: [("Blue", .string("blue")), ("Purple", .string("purple")), ("Green", .string("green")), ("Red", .string("red")), ("Dark", .string("dark"))], rebuilds: false),
        .options(key: "pegs", label: "Peg colors", options: [("Rainbow", .string("rainbow")), ("By pitch", .string("pitch")), ("Yellow", .string("mono"))], rebuilds: false),
        .section("Cube"),
        .options(key: "cube", label: "Style", options: [("Outline", .string("outline")), ("Solid", .string("solid")), ("Glass", .string("glass"))], rebuilds: false),
        .options(key: "cubeColor", label: "Color", options: [("Yellow", .string("yellow")), ("Cyan", .string("cyan")), ("Pink", .string("pink")), ("Green", .string("green")), ("Orange", .string("orange")), ("White", .string("white"))], rebuilds: false),
        .options(key: "cubeTex", label: "Texture", options: [("Plain", .string("plain")), ("Grid", .string("grid")), ("Stripes", .string("stripes")), ("Checker", .string("checker")), ("Dots", .string("dots")), ("Bricks", .string("bricks")), ("Carbon", .string("carbon")), ("Stars", .string("stars")), ("Gradient", .string("gradient")), ("Rainbow", .string("rainbow")), ("My image", .string("custom"))], rebuilds: false),
        .customImage(key: "cubeTex", label: "Your own cube image"),
        .options(key: "outline", label: "Outline", options: [("On", .number(1)), ("Off", .number(0))], rebuilds: false),
        .options(key: "trail", label: "Trail", options: [("Off", .number(0)), ("Short", .number(1)), ("Long", .number(2))], rebuilds: false),
        .section("Walls"),
        .options(key: "showPegs", label: "Pegs (the colored walls)", options: [("Show", .number(1)), ("Hide", .number(0))], rebuilds: false),
        .options(key: "wallTex", label: "Wall texture", options: [("Plain", .string("plain")), ("Bricks", .string("bricks")), ("Tiles", .string("tiles")), ("Dots", .string("dots")), ("Stripes", .string("stripes")), ("Stone", .string("stone")), ("My image", .string("custom"))], rebuilds: false),
        .customImage(key: "wallTex", label: "Your own wall image"),
        .options(key: "floorTex", label: "Cave floor", options: [("Black", .string("black")), ("Grid", .string("grid")), ("Dots", .string("dots")), ("Stars", .string("stars"))], rebuilds: false),
        .section("Effects"),
        .options(key: "glow", label: "Glow", options: [("Off", .number(0)), ("Low", .number(1)), ("High", .number(2)), ("Ultra", .number(3))], rebuilds: false),
        .options(key: "flash", label: "Flash on hit", options: [("Off", .number(0)), ("Subtle", .number(0.5)), ("Strong", .number(1))], rebuilds: false),
        .options(key: "parts", label: "Particles", options: [("Off", .number(0)), ("Low", .number(0.5)), ("Normal", .number(1)), ("Lots", .number(2))], rebuilds: false),
        .options(key: "haptics", label: "Haptics", options: [("Off", .number(0)), ("Light", .number(0.5)), ("On", .number(1))], rebuilds: false),
        .section("Display"),
        .options(key: "frame", label: "Screen shape", options: [("Full screen", .string("fill")), ("Square 1:1", .string("sq"))], rebuilds: false),
        .options(key: "res", label: "Sharpness", options: [("Battery saver", .number(1)), ("Normal", .number(1.5)), ("Crisp", .number(2))], rebuilds: false),
        .section("Audio"),
        .range(key: "vol", label: "Volume", min: 0, max: 1, step: 0.05, rebuilds: false, format: pct),
        .range(key: "latency", label: "Sync offset", min: -200, max: 200, step: 5, rebuilds: false, format: { ($0 > 0 ? "+" : "") + String(Int($0)) + " ms" }),
    ]
}

extension Settings {
    /// Generic key access for the settings UI (keys match the web).
    public subscript(key: String) -> SettingValue {
        get {
            switch key {
            case "speed": return .number(speed); case "size": return .number(size); case "helpers": return .number(helpers)
            case "gap": return .number(gap); case "turn": return .number(turn); case "sens": return .number(sens)
            case "zoom": return .number(zoom); case "glow": return .number(glow); case "parts": return .number(parts)
            case "res": return .number(res); case "vol": return .number(vol)
            case "haptics": return .number(haptics); case "latency": return .number(latency)
            case "trail": return .number(trail); case "flash": return .number(flash)
            case "outline": return .number(outline); case "showPegs": return .number(showPegs)
            case "walls": return .string(walls); case "detect": return .string(detect)
            case "cubeTex": return .string(cubeTex); case "cubeColor": return .string(cubeColor)
            case "wall": return .string(wall); case "pegs": return .string(pegs); case "frame": return .string(frame)
            case "inst": return .string(inst); case "wallTex": return .string(wallTex); case "floorTex": return .string(floorTex)
            case "cube": return .string(cube)
            default: return .number(0)
            }
        }
        set {
            switch (key, newValue) {
            case ("speed", .number(let v)): speed = v; case ("size", .number(let v)): size = v; case ("helpers", .number(let v)): helpers = v
            case ("gap", .number(let v)): gap = v; case ("turn", .number(let v)): turn = v; case ("sens", .number(let v)): sens = v
            case ("zoom", .number(let v)): zoom = v; case ("glow", .number(let v)): glow = v; case ("parts", .number(let v)): parts = v
            case ("res", .number(let v)): res = v; case ("vol", .number(let v)): vol = v
            case ("haptics", .number(let v)): haptics = v; case ("latency", .number(let v)): latency = v
            case ("trail", .number(let v)): trail = v; case ("flash", .number(let v)): flash = v
            case ("outline", .number(let v)): outline = v; case ("showPegs", .number(let v)): showPegs = v
            case ("walls", .string(let v)): walls = v; case ("detect", .string(let v)): detect = v
            case ("cubeTex", .string(let v)): cubeTex = v; case ("cubeColor", .string(let v)): cubeColor = v
            case ("wall", .string(let v)): wall = v; case ("pegs", .string(let v)): pegs = v; case ("frame", .string(let v)): frame = v
            case ("inst", .string(let v)): inst = v; case ("wallTex", .string(let v)): wallTex = v; case ("floorTex", .string(let v)): floorTex = v
            case ("cube", .string(let v)): cube = v
            default: break
            }
        }
    }
}
