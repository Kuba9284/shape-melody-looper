import Foundation

/// Reference port of the short-array path of V8's TimSort (CountAndMakeRun + BinaryInsertionSort).
///
/// The web generator shuffles the four helper spawn directions with `.sort(() => rnd() - .5)`.
/// How many comparator calls (= RNG draws) happen, and in what order, depends on V8's algorithm,
/// so the native port must reproduce it exactly or every later random choice diverges.
/// Translated line-for-line from `v8sort()` in tests/v8sort-check.js, which is verified against
/// the real Array.prototype.sort (20000/20000 identical, including draw count).
/// Valid for arrays shorter than 64 elements (V8 uses a single run there).
public func v8Sort<T>(_ a: inout [T], _ cmp: (T, T) -> Double) {
    let n = a.count
    if n < 2 { return }
    // CountAndMakeRun(0, n)
    var run = 2
    let desc = cmp(a[1], a[0]) < 0
    var prev = a[1]
    var i = 2
    while i < n {
        let cur = a[i]
        let o = cmp(cur, prev)
        if desc ? (o >= 0) : (o < 0) { break }
        prev = cur
        run += 1
        i += 1
    }
    if desc {
        var lo = 0, hi = run - 1
        while lo < hi { a.swapAt(lo, hi); lo += 1; hi -= 1 }
    }
    // BinaryInsertionSort(0, run, n)
    var start = run
    while start < n {
        var left = 0, right = start
        let pivot = a[right]
        while left < right {
            let mid = left + ((right - left) >> 1)
            if cmp(pivot, a[mid]) < 0 { right = mid } else { left = mid + 1 }
        }
        var p = start
        while p > left { a[p] = a[p - 1]; p -= 1 }
        a[left] = pivot
        start += 1
    }
}
