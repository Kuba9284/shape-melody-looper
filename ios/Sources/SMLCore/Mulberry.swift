import Foundation

/// mulberry32, bit-for-bit the same as the web version:
///   const mulberry=a=>()=>{a|=0;a=a+0x6D2B79F5|0;let t=Math.imul(a^a>>>15,1|a);
///     t=t+Math.imul(t^t>>>7,61|t)^t;return((t^t>>>14)>>>0)/4294967296}
/// JS int32 arithmetic and UInt32 wrapping arithmetic give identical bit patterns, so UInt32 is used throughout.
public final class Mulberry {
    private var a: UInt32
    public init(seed: UInt32) { a = seed }

    public func next() -> Double {
        a = a &+ 0x6D2B79F5
        var t = (a ^ (a >> 15)) &* (1 | a)
        t = (t &+ ((t ^ (t >> 7)) &* (61 | t))) ^ t
        return Double(t ^ (t >> 14)) / 4294967296.0
    }
}

/// JavaScript `Math.round`: ties go toward +infinity.
@inline(__always) public func jsRound(_ x: Double) -> Double { (x + 0.5).rounded(.down) }

@inline(__always) public func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double { min(b, max(a, v)) }
