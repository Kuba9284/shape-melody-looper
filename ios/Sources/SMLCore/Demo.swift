import Foundation

/// Built-in demo melody, a Swift port of the web `makeDemo()` (OfflineAudioContext): 120 bpm, 8 bars, a square-wave
/// lead through a 2.6 kHz low-pass plus a sine bass through a 500 Hz low-pass, 44.1 kHz mono. Synthesized at runtime,
/// so no audio asset ships (AGENTS.md rule 3).
///
/// Not bit-identical to WebAudio: its square wave is a band-limited PeriodicWave, here it is a band-limited sum of odd
/// harmonics. Same notes, same envelopes, same filters, so the detector finds the same musical events, but the layout
/// is not guaranteed to equal the web one for the demo song.
public enum Demo {
    public static let sampleRate = 44100.0
    public static let duration = 16.0
    static let patterns: [[String]] = [
        "0 - 7 - 12 - 7 - 10 - 7 - 3 - 7 -", "0 7 12 7 10 7 3 7 0 7 12 7 15 12 10 7",
        "5 - 12 - 8 - 12 - 7 - 10 - 3 - 0 -", "0 3 7 3 12 - 10 - 7 - 3 - 0 - - -",
    ].map { $0.split(separator: " ").map(String.init) }

    /// WebAudio lowpass biquad (Q in dB, default 1), direct form I.
    struct Lowpass {
        var b0 = 0.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0, x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
        init(cutoff: Double, sr: Double, qDB: Double = 1) {
            let w0 = 2 * Double.pi * cutoff / sr, alpha = sin(w0) / (2 * pow(10, qDB / 20)), c = cos(w0), a0 = 1 + alpha
            b0 = (1 - c) / 2 / a0; b1 = (1 - c) / a0; b2 = b0; a1 = -2 * c / a0; a2 = (1 - alpha) / a0
        }
        mutating func run(_ x: Double) -> Double {
            let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = x; y2 = y1; y1 = y
            return y
        }
    }

    static func tone(_ out: inout [Float], at t: Double, freq f: Double, square: Bool, vol: Double, len: Double, lp: Double) {
        let sr = sampleRate
        var filter = Lowpass(cutoff: lp, sr: sr)
        let start = Int(t * sr), end = min(out.count, Int((t + len + 0.02) * sr))
        if start >= end { return }
        let harmonics = square ? Array(stride(from: 1, through: 41, by: 2).filter { Double($0) * f < 9000 }) : [1]
        for i in start..<end {
            let u = Double(i) / sr - t
            var env: Double
            if u < 0.006 { env = 0.0001 + (vol - 0.0001) * (u / 0.006) }                      // linearRampToValueAtTime
            else if u < len { env = vol * pow(0.0005 / vol, (u - 0.006) / (len - 0.006)) }     // exponentialRampToValueAtTime
            else { env = 0.0005 }                                                              // held until the oscillator stops
            var s = 0.0
            for k in harmonics { s += sin(2 * Double.pi * f * Double(k) * Double(i) / sr) / Double(k) }
            if square { s *= 4 / Double.pi }
            out[i] += Float(filter.run(s) * env)
        }
    }

    public static func make() -> [Float] {
        let beat = 0.5
        var out = [Float](repeating: 0, count: Int((sampleRate * duration).rounded(.up)))
        for b in 0..<8 {
            let pat = patterns[b % 4], root = [0.0, 0, 5, 3][b % 4]
            for i in 0..<16 where pat[i] != "-" {
                tone(&out, at: Double(b * 16 + i) * beat / 4, freq: 220 * pow(2, Double(pat[i])! / 12), square: true, vol: 0.16, len: 0.2, lp: 2600)
            }
            for k in 0..<4 {
                tone(&out, at: Double(b * 4 + k) * beat, freq: 55 * pow(2, root / 12), square: false, vol: 0.4, len: 0.42, lp: 500)
            }
        }
        return out
    }
}
