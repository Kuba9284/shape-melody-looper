import Foundation

/// Port of the web onset detector (`fft`, `analyze`, `pick`).
///
/// Numerics mirror JavaScript on purpose: spectra, flux and the windows are stored as Float32 (JS Float32Array),
/// while intermediate arithmetic is done in Double (JS numbers). That keeps results as close to the web as the
/// platform math library allows. Parity is defined as onset-list agreement within tolerance, not bit equality
/// (iOS-port-plan.md section 9): cos/sin/log1p/hypot may differ from V8's in the last ulp.
public enum Detector {
    public static let N = 2048
    public static let HOP = 512

    public struct Analysis {
        public var F: [Float]      // normalized spectral flux per frame
        public var PF: [Float]     // dominant frequency (Hz) per frame
        public var sampleRate: Double
    }

    /// In-place iterative radix-2 FFT with the same twiddle recurrence as the JS version.
    static func fft(_ re: UnsafeMutablePointer<Float>, _ im: UnsafeMutablePointer<Float>, _ n: Int) {
        var j = 0
        for i in 1..<n {
            var b = n >> 1
            while j & b != 0 { j ^= b; b >>= 1 }
            j ^= b
            if i < j { swap(&re[i], &re[j]); swap(&im[i], &im[j]) }
        }
        var L = 2
        while L <= n {
            let a = -2 * Double.pi / Double(L), wr = cos(a), wi = sin(a), h = L >> 1
            var i = 0
            while i < n {
                var cr = 1.0, ci = 0.0
                for k in 0..<h {
                    let u = i + k, v = u + h
                    let tr = Double(re[v]) * cr - Double(im[v]) * ci
                    let ti = Double(re[v]) * ci + Double(im[v]) * cr
                    re[v] = Float(Double(re[u]) - tr); im[v] = Float(Double(im[u]) - ti)
                    re[u] = Float(Double(re[u]) + tr); im[u] = Float(Double(im[u]) + ti)
                    let t = cr * wr - ci * wi
                    ci = cr * wi + ci * wr
                    cr = t
                }
                i += L
            }
            L <<= 1
        }
    }

    /// Convenience for tests and small inputs (copies the channels).
    public static func analyze(channels: [[Float]], sampleRate SR: Double, improved: Bool = false, progress: ((Double) -> Void)? = nil) -> Analysis {
        let ptrs = channels.map { c -> UnsafeMutableBufferPointer<Float> in
            let p = UnsafeMutableBufferPointer<Float>.allocate(capacity: c.count)
            _ = p.initialize(from: c)
            return p
        }
        defer { ptrs.forEach { $0.deallocate() } }
        return analyze(pointers: ptrs.map { UnsafeBufferPointer($0) }, sampleRate: SR, improved: improved, progress: progress)
    }

    /// Heavy step, once per song. Independent of settings. Reads the decoded channels in place (no copy), so a
    /// 12-minute stereo song is not duplicated in memory.
    /// `improved` (native-only) changes how the flux is computed, never `pick`:
    ///  - adaptive whitening: each bin is divided by its own slowly decaying peak (about 1.5 s), so a quiet new note on top of a loud
    ///    sustained sound or a loud bass still shows up instead of being masked by it;
    ///  - SuperFlux reference: the previous frame is max-filtered over neighbouring bins, so vibrato and pitch glides stop counting as onsets.
    /// With `improved == false` the numbers are exactly the web's (the parity tests check that).
    public static func analyze(pointers channels: [UnsafeBufferPointer<Float>], sampleRate SR: Double, improved: Bool = false, progress: ((Double) -> Void)? = nil) -> Analysis {
        let L = channels.first?.count ?? 0, ch = Double(channels.count)
        var m = [Float](repeating: 0, count: L)
        for c in channels { for i in 0..<L { m[i] = Float(Double(m[i]) + Double(c[i]) / ch) } }
        let nf = max(0, Int(((Double(L - N)) / Double(HOP)).rounded(.down)))
        let kmax = Int(min(Double(N / 2 - 1), (5000.0 * Double(N) / SR).rounded(.down)))
        let k0 = Int((80.0 * Double(N) / SR).rounded(.up)), k1 = Int((2000.0 * Double(N) / SR).rounded(.down))
        let win: [Float] = (0..<N).map { Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(N))) }
        var re = [Float](repeating: 0, count: N), im = [Float](repeating: 0, count: N)
        var prev = [Float](repeating: 0, count: kmax + 1), cur = [Float](repeating: 0, count: kmax + 1)
        var wp = [Double](repeating: 2, count: kmax + 1)          // whitening peaks (improved mode)
        let decay = exp(-Double(HOP) / (SR * 1.5))
        var F = [Float](repeating: 0, count: nf), PF = [Float](repeating: 0, count: nf)
        m.withUnsafeBufferPointer { mp in
            re.withUnsafeMutableBufferPointer { rp in
                im.withUnsafeMutableBufferPointer { ip in
                    for f in 0..<nf {
                        for i in 0..<N { rp[i] = Float(Double(mp[f * HOP + i]) * Double(win[i])); ip[i] = 0 }
                        fft(rp.baseAddress!, ip.baseAddress!, N)
                        var fl = 0.0, pk = 0, pm = 0.0
                        for k in 0...kmax {
                            let mg = hypot(Double(rp[k]), Double(ip[k]))
                            var d: Double
                            if improved {
                                wp[k] = max(wp[k] * decay, mg, 2)
                                cur[k] = Float(log1p(10 * mg / wp[k]))
                                let ref = max(prev[k], k > 0 ? prev[k - 1] : 0, k < kmax ? prev[k + 1] : 0)
                                d = Double(cur[k]) - Double(ref)
                            } else {
                                cur[k] = Float(log1p(10 * mg))
                                d = Double(cur[k]) - Double(prev[k])
                            }
                            if d > 0 { fl += d }
                            if k >= k0 && k <= k1 && mg > pm { pm = mg; pk = k }
                        }
                        F[f] = Float(fl)
                        PF[f] = Float(Double(pk) * SR / Double(N))
                        swap(&prev, &cur)
                        if let progress, f % 400 == 0 { progress(Double(f) / Double(max(1, nf))) }
                    }
                }
            }
        }
        let s = F.sorted()
        let idx = Int((Double(s.count) * 0.95).rounded(.down))
        let p95v: Float = idx < s.count ? s[idx] : 0
        let p95 = p95v != 0 ? Double(p95v) : 1
        for i in 0..<nf { F[i] = Float(Double(F[i]) / p95) }
        return Analysis(F: F, PF: PF, sampleRate: SR)
    }

    /// Cheap step, re-run whenever the sensitivity changes. `T` is the song duration (the web version reads a global).
    /// `masking` (native-only, used by the Improved mode): a weak onset shortly after a much stronger one is dropped. On plucked notes the
    /// flux shows a faint ghost about 100 ms after every real onset (measured in CI on synthetic notes: strength 0.1-0.3 of the real
    /// one), which made the cube bounce on notes that were not there. Real fast passages have similar strengths and are unaffected.
    public static func pick(_ A: Analysis, sens: Double, duration T: Double, masking: Bool = false) -> [Note] {
        let F = A.F, PF = A.PF, SR = A.sampleRate, n = F.count
        let d = 0.55 - 0.5 * sens, w = 10
        var pre = [Double](repeating: 0, count: n + 1)
        for i in 0..<n { pre[i + 1] = pre[i] + Double(F[i]) }
        var out: [Note] = []
        var lt = -1.0
        for i in stride(from: 3, to: n - 4, by: 1) {
            let v = Double(F[i])
            if v <= 0 { continue }
            var mx = true
            for j in -3...3 where Double(F[i + j]) > v { mx = false; break }
            if !mx { continue }
            let a = max(0, i - w), z = min(n, i + w + 1)
            let mean = (pre[z] - pre[a]) / Double(z - a)
            if v < mean + d { continue }
            let t = (Double(i * HOP) + Double(N / 2)) / SR - 0.02
            if t - lt < 0.05 || t < 0.05 || t > T - 0.2 { continue }
            lt = t
            let p2 = Double(PF[i + 2]), p0 = Double(PF[i])
            let f = p2 != 0 ? p2 : (p0 != 0 ? p0 : 220)
            let pc = ((12 * log2(f / 261.63)).truncatingRemainder(dividingBy: 12) + 12).truncatingRemainder(dividingBy: 12)
            if masking, let last = out.last, t - last.t < 0.15, v < 0.35 * last.strength { continue }
            out.append(Note(t: t, f: f, hue: Int(jsRound(pc / 12 * 360)), strength: v))
        }
        return out
    }
}
