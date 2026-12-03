import XCTest
@testable import SMLCore

/// Golden files are produced by the REAL web script: `node tests/golden.js` (see AGENTS.md section 7).
/// These tests assert that the Swift core reproduces them.
final class ParityTests: XCTestCase {
    static let goldenDir: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("tests/golden")

    func load(_ name: String) throws -> Any {
        try JSONSerialization.jsonObject(with: Data(contentsOf: Self.goldenDir.appendingPathComponent(name)))
    }
    func d(_ x: Any?) -> Double { (x as? NSNumber)?.doubleValue ?? .infinity }   // JSON null == Infinity (tail cave)
    func arr(_ x: Any?) -> [Any] { x as? [Any] ?? [] }
    func obj(_ x: Any?) -> [String: Any] { x as? [String: Any] ?? [:] }

    // MARK: RNG

    func testMulberryMatchesWeb() throws {
        for v in arr(try load("_rng.json")) {
            let o = obj(v), seed = UInt32(d(o["seed"])), r = Mulberry(seed: seed)
            // Integer-exact: the generator output is k / 2^32, so compare k. (Decimal parsing in JSONSerialization can be
            // off by 1 ulp, so comparing the printed doubles would test Foundation, not the RNG.)
            for (i, expected) in arr(o["ints"]).enumerated() {
                XCTAssertEqual(UInt32(r.next() * 4294967296.0), UInt32(d(expected)), "seed \(seed) draw \(i)")
            }
        }
    }

    // MARK: V8 sort draw order

    func testV8SortMatchesWebDrawOrder() throws {
        for v in arr(try load("_sort.json")) {
            let o = obj(v), seed = UInt32(d(o["seed"])), r = Mulberry(seed: seed)
            var dirs: [(Double, Double)] = [(1, 1), (1, -1), (-1, 1), (-1, -1)], calls = 0
            v8Sort(&dirs) { _, _ in calls += 1; return r.next() - 0.5 }
            XCTAssertEqual(calls, Int(d(o["calls"])), "seed \(seed): comparator call count")
            let expected = arr(o["order"]).map { arr($0).map { d($0) } }
            XCTAssertEqual(dirs.map { [$0.0, $0.1] }, expected, "seed \(seed): order")
        }
    }

    // MARK: layout parity + invariants

    struct Loaded { var name: String; var settings: Settings; var T: Double; var notes: [Note]; var json: [String: Any] }

    func loadCases() throws -> [Loaded] {
        let files = try FileManager.default.contentsOfDirectory(atPath: Self.goldenDir.path)
            .filter { $0.hasSuffix(".json") && !$0.hasPrefix("_") }.sorted()
        XCTAssertFalse(files.isEmpty, "no golden files found; run `node tests/golden.js`")
        return try files.map { f in
            let j = obj(try load(f))
            let sData = try JSONSerialization.data(withJSONObject: j["settings"] ?? [:])
            var settings = try JSONDecoder().decode(Settings.self, from: sData)
            settings.walls = "classic"   // the golden files come from the web algorithm
            let notes = arr(j["notes"]).map { n -> Note in let o = obj(n); return Note(t: d(o["t"]), f: d(o["f"]), hue: Int(d(o["hue"]))) }
            return Loaded(name: f, settings: settings, T: d(j["T"]), notes: notes, json: obj(j["layout"]))
        }
    }

    func near(_ a: Double, _ b: Double, _ tol: Double = 1e-6) -> Bool { a == b || abs(a - b) <= tol }

    func testLayoutMatchesWeb() throws {
        for c in try loadCases() {
            guard let L = LayoutGenerator(notes: c.notes, duration: c.T, settings: c.settings).build() else { XCTFail("\(c.name): build failed"); continue }
            let g = c.json
            XCTAssertEqual(Int(L.seed), Int(d(g["SEED"])), "\(c.name) seed")
            let gActors = arr(g["actors"]), gCaves = arr(g["caves"]), gPegs = arr(g["pegs"]), gEv = arr(g["ev"])
            XCTAssertEqual(L.actors.count, gActors.count, "\(c.name) actor count")
            XCTAssertEqual(L.caves.count, gCaves.count, "\(c.name) cave count")
            XCTAssertEqual(L.pegs.count, gPegs.count, "\(c.name) peg count")
            XCTAssertEqual(L.events.count, gEv.count, "\(c.name) event count")
            guard L.actors.count == gActors.count, L.caves.count == gCaves.count, L.pegs.count == gPegs.count, L.events.count == gEv.count else { continue }

            for (i, (blk, gj)) in zip(L.caves, gCaves).enumerated() { compareBlock(blk, obj(gj), "\(c.name) cave \(i)") }
            for (i, (blk, gj)) in zip(L.pegs, gPegs).enumerated() { compareBlock(blk, obj(gj), "\(c.name) peg \(i)") }
            for (ai, (A, gj)) in zip(L.actors, gActors).enumerated() {
                let o = obj(gj), pts = arr(o["pts"])
                XCTAssertEqual(A.small, (o["small"] as? Bool) ?? false, "\(c.name) actor \(ai) small")
                XCTAssertEqual(A.pts.count, pts.count, "\(c.name) actor \(ai) pts")
                XCTAssertTrue(near(A.sq, d(o["sq"])) && near(A.pw, d(o["pw"])) && near(A.ph, d(o["ph"])), "\(c.name) actor \(ai) size")
                XCTAssertTrue(near(A.spawnT, d(o["spawnT"])) && near(A.endT, d(o["endT"])), "\(c.name) actor \(ai) window")
                for (pi, (p, pj)) in zip(A.pts, pts).enumerated() {
                    let q = obj(pj)
                    XCTAssertTrue(near(p.t, d(q["t"])) && near(p.x, d(q["x"])) && near(p.y, d(q["y"])), "\(c.name) actor \(ai) pt \(pi)")
                }
            }
            for (i, (e, ej)) in zip(L.events, gEv).enumerated() {
                let o = obj(ej)
                XCTAssertEqual(e.actor, Int(d(o["a"])), "\(c.name) ev \(i) actor")
                XCTAssertEqual(e.hue, Int(d(o["hue"])), "\(c.name) ev \(i) hue")
                XCTAssertTrue(near(e.t, d(o["t"])) && near(e.cx, d(o["cx"])) && near(e.cy, d(o["cy"])) && near(e.nx, d(o["nx"])) && near(e.ny, d(o["ny"])), "\(c.name) ev \(i)")
            }
        }
    }

    func testLayoutParityIsNotVacuous() throws {
        var events = 0, helpers = 0
        for c in try loadCases() {
            let L = LayoutGenerator(notes: c.notes, duration: c.T, settings: c.settings).build()!
            events += L.events.count; helpers += L.actors.count - 1
        }
        XCTAssertGreaterThan(events, 1500, "corpus should exercise >1500 bounces")
        XCTAssertGreaterThan(helpers, 20, "corpus should exercise helper cubes")
    }

    func compareBlock(_ b: Block, _ o: [String: Any], _ label: String) {
        let r = arr(o["r"]).map { d($0) }
        XCTAssertTrue(r.count == 4 && near(b.r.x0, r[0]) && near(b.r.y0, r[1]) && near(b.r.x1, r[2]) && near(b.r.y1, r[3]), "\(label) rect")
        XCTAssertEqual(b.hue, Int(d(o["hue"])), "\(label) hue")
        XCTAssertEqual(b.sm, (o["sm"] as? Bool) ?? false, "\(label) sm")
        XCTAssertTrue(near(b.t, d(o["t"])), "\(label) t")
    }

    /// AGENTS.md section 5, checked on the Swift output directly (independent of the golden files).
    func testInvariants() throws {
        for c in try loadCases() {
            guard let L = LayoutGenerator(notes: c.notes, duration: c.T, settings: c.settings).build() else { XCTFail("\(c.name): build failed"); continue }
            var pegInCave = 0, overlap = 0, badSpeed = 0
            for p in L.pegs { for cv in L.caves where cv.t < .infinity && p.r.hits(cv.r) { pegInCave += 1 } }
            for A in L.actors {
                for j in 0..<(A.pts.count - 1) {
                    let P = A.pts[j], Q = A.pts[j + 1], dt = Q.t - P.t
                    if dt < 1e-6 { continue }
                    if abs(abs((Q.x - P.x) / dt) - L.U) > 0.5 || abs(abs((Q.y - P.y) / dt) - L.U) > 0.5 { badSpeed += 1 }
                    let m = max(2, Int((dt / 0.01).rounded(.up)))
                    for q in 0...m {
                        let u = Double(q) / Double(m), x = P.x + (Q.x - P.x) * u, y = P.y + (Q.y - P.y) * u
                        let sq = Rect(x - A.sq, y - A.sq, x + A.sq, y + A.sq)
                        if L.pegs.contains(where: { sq.hits($0.r) }) { overlap += 1; break }
                    }
                }
            }
            XCTAssertEqual(pegInCave, 0, "\(c.name) pegInCave"); XCTAssertEqual(overlap, 0, "\(c.name) cubeOverlapsPeg"); XCTAssertEqual(badSpeed, 0, "\(c.name) badSpeed")
            XCTAssertEqual(L.events.count, L.actors.reduce(0) { $0 + $1.notes.count }, "\(c.name) ev count")
            XCTAssertEqual(L.events.map { $0.t }, L.events.map { $0.t }.sorted(), "\(c.name) ev sorted")
        }
    }

    func testDeterministic() throws {
        let c = try loadCases().first { $0.name.hasPrefix("fast") }!
        let a = LayoutGenerator(notes: c.notes, duration: c.T, settings: c.settings).build()!
        let b = LayoutGenerator(notes: c.notes, duration: c.T, settings: c.settings).build()!
        XCTAssertEqual(a.events.map { $0.cx }, b.events.map { $0.cx })
        XCTAssertEqual(a.pegs.map { $0.r }, b.pegs.map { $0.r })
    }

    // MARK: detector

    func floats(_ b64: String) -> [Float] {
        let data = Data(base64Encoded: b64)!
        return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    func testDetectorMatchesWeb() throws {
        let j = obj(try load("_detector.json"))
        let sr = d(j["sampleRate"]), T = d(j["duration"])
        let samples = floats(j["samples"] as! String), webF = floats(j["F"] as! String), webPF = floats(j["PF"] as! String)
        let A = Detector.analyze(channels: [samples], sampleRate: sr)
        XCTAssertEqual(A.F.count, webF.count, "frame count")
        guard A.F.count == webF.count else { return }
        var maxDiff: Float = 0, pfSame = 0
        for i in 0..<webF.count { maxDiff = max(maxDiff, abs(A.F[i] - webF[i])); if abs(A.PF[i] - webPF[i]) < 0.5 { pfSame += 1 } }
        XCTAssertLessThan(maxDiff, 1e-3, "normalized flux max abs diff")
        XCTAssertGreaterThanOrEqual(Double(pfSame) / Double(webF.count), 0.99, "dominant-frequency agreement")
        for (sens, webPicks) in obj(j["picks"]) {
            let mine = Detector.pick(A, sens: Double(sens)!, duration: T), web = arr(webPicks).map { obj($0) }
            XCTAssertEqual(mine.count, web.count, "onset count at sens \(sens)")
            for (m, w) in zip(mine, web) {
                XCTAssertLessThan(abs(m.t - d(w["t"])), 0.005, "onset time at sens \(sens)")
                XCTAssertEqual(m.hue, Int(d(w["hue"])), "onset hue at sens \(sens)")
            }
        }
    }

    // MARK: native detector (improved) vs. synthetic ground truth

    /// Plucked notes at known times: a 5 ms attack, an exponential decay, three harmonics.
    func syntheticNotes(times: [Double], freqs: [Double], T: Double, sr: Double, drone: Bool) -> [Float] {
        var x = [Float](repeating: 0, count: Int(T * sr))
        for (n, t0) in times.enumerated() {
            let f = freqs[n % freqs.count], s0 = Int(t0 * sr)
            for i in 0..<min(Int(0.5 * sr), x.count - s0) {
                let t = Double(i) / sr, env = min(1, t / 0.005) * exp(-t * 7)
                let v = sin(2 * .pi * f * t) + 0.4 * sin(4 * .pi * f * t) + 0.2 * sin(6 * .pi * f * t)
                x[s0 + i] += Float(0.35 * env * v)
            }
        }
        if drone { for i in 0..<x.count { x[i] += Float(0.25 * sin(2 * .pi * 110 * Double(i) / sr)) } }
        return x
    }

    func score(_ found: [Note], _ truth: [Double], tol: Double = 0.06) -> (recall: Double, precision: Double, medianErr: Double) {
        var hit = 0, matched = Set<Int>(), errs: [Double] = []
        for t in truth {
            if let j = found.indices.min(by: { abs(found[$0].t - t) < abs(found[$1].t - t) }), abs(found[j].t - t) <= tol { hit += 1; matched.insert(j); errs.append(abs(found[j].t - t)) }
        }
        let good = matched.count
        return (Double(hit) / Double(truth.count), found.isEmpty ? 0 : Double(good) / Double(found.count), errs.sorted()[errs.count / 2])
    }

    func testDetectorsFindKnownNotes() throws {
        let sr = 44100.0, T = 12.0
        let truth = stride(from: 0.6, to: 11.0, by: 0.4).map { $0 }
        let freqs = [262.0, 330, 392, 523, 440, 349]
        for drone in [false, true] {
            let x = syntheticNotes(times: truth, freqs: freqs, T: T, sr: sr, drone: drone)
            for improved in [false, true] {
                let A = Detector.analyze(channels: [x], sampleRate: sr, improved: improved)
                let s = score(Detector.pick(A, sens: 0.5, duration: T, masking: improved), truth)
                print("DETECT drone=\(drone) improved=\(improved) recall=\(s.recall) precision=\(s.precision) medianErr=\(s.medianErr)")
                if !drone {
                    let f = Detector.pick(A, sens: 0.5, duration: T, masking: improved)
                    print("DETECT times improved=\(improved): " + f.prefix(14).map { String(format: "%.3f", $0.t) }.joined(separator: " ") + " | strengths " + f.prefix(14).map { String(format: "%.2f", $0.strength) }.joined(separator: " "))
                    XCTAssertGreaterThan(s.recall, 0.9, "clean notes, improved=\(improved)")
                    XCTAssertLessThan(s.medianErr, 0.045, "timing, improved=\(improved)")
                    if improved { XCTAssertGreaterThan(s.precision, 0.85, "improved mode should not invent notes") }
                }
            }
        }
    }

    // MARK: free-standing walls: same invariants as the classic layout, and more notes land on the main cube

    func testTightWallsKeepInvariants() throws {
        var s = Settings(); s.walls = "tight"; s.helpers = 2
        for (n, lo, hi) in [(120, 0.05, 0.15), (300, 0.045, 0.12), (60, 0.2, 0.5)] {
            let r = Mulberry(seed: UInt32(n))
            var t = 0.3; var notes: [Note] = []
            for i in 0..<n { t += lo + r.next() * (hi - lo); notes.append(Note(t: t, f: 440, hue: i * 37 % 360)) }
            guard let L = LayoutGenerator(notes: notes, duration: t + 1, settings: s).build() else { XCTFail("tight build failed n=\(n)"); continue }
            var pegInCave = 0, overlap = 0, badSpeed = 0
            for p in L.pegs { for cv in L.caves where cv.t < .infinity && p.r.hits(cv.r) { pegInCave += 1 } }
            for A in L.actors {
                for j in 0..<(A.pts.count - 1) {
                    let P = A.pts[j], Q = A.pts[j + 1], dt = Q.t - P.t
                    if dt < 1e-6 { continue }
                    if abs(abs((Q.x - P.x) / dt) - L.U) > 0.5 || abs(abs((Q.y - P.y) / dt) - L.U) > 0.5 { badSpeed += 1 }
                    let m = max(2, Int((dt / 0.01).rounded(.up)))
                    for q in 0...m {
                        let u = Double(q) / Double(m), x = P.x + (Q.x - P.x) * u, y = P.y + (Q.y - P.y) * u
                        let sq = Rect(x - A.sq, y - A.sq, x + A.sq, y + A.sq)
                        if L.pegs.contains(where: { sq.hits($0.r) }) { overlap += 1; break }
                    }
                }
            }
            XCTAssertEqual(pegInCave, 0, "tight n=\(n) pegInCave"); XCTAssertEqual(overlap, 0, "tight n=\(n) overlap"); XCTAssertEqual(badSpeed, 0, "tight n=\(n) badSpeed")
            XCTAssertEqual(L.events.map { $0.t }, L.events.map { $0.t }.sorted())
            var c = s; c.walls = "classic"
            let C = LayoutGenerator(notes: notes, duration: t + 1, settings: c).build()
            print("TIGHT n=\(n): main-cube notes \(L.actors[0].notes.count) vs classic \(C?.actors[0].notes.count ?? -1); helpers \(L.actors.count - 1) vs \((C?.actors.count ?? 1) - 1)")
        }
    }

    // MARK: settings


    func testSettingsDecodeMergesOverDefaults() throws {
        let s = try JSONDecoder().decode(Settings.self, from: Data(#"{"speed":300,"wall":"red"}"#.utf8))
        XCTAssertEqual(s.speed, 300); XCTAssertEqual(s.wall, "red"); XCTAssertEqual(s.size, 22); XCTAssertEqual(s.helpers, 2)
        XCTAssertEqual(Settings(), try JSONDecoder().decode(Settings.self, from: Data("{}".utf8)))
    }

    // MARK: demo song end-to-end (decode-free): synth -> analyze -> pick -> build

    func testDemoSongProducesPlayableLayout() throws {
        let samples = Demo.make()
        XCTAssertEqual(samples.count, 705_600)
        XCTAssertGreaterThan(samples.map { abs($0) }.max()!, 0.05, "demo is audible")
        XCTAssertLessThan(samples.map { abs($0) }.max()!, 2.0, "demo does not blow up")
        let A = Detector.analyze(channels: [samples], sampleRate: Demo.sampleRate)
        let notes = Detector.pick(A, sens: 0.5, duration: Demo.duration)
        // 8 bars: lead notes (rests removed) + 4 bass hits per bar. The exact count depends on the detector, but it must
        // find a clearly musical number of onsets, not 0 and not hundreds.
        XCTAssertGreaterThan(notes.count, 40, "found \(notes.count) onsets")
        XCTAssertLessThan(notes.count, 160, "found \(notes.count) onsets")
        let L = LayoutGenerator(notes: notes, duration: Demo.duration, settings: Settings()).build()
        XCTAssertNotNil(L, "demo must build at default settings")
        print("DEMO onsets \(notes.count) events \(L?.events.count ?? 0) helpers \((L?.actors.count ?? 1) - 1)")
    }
}
