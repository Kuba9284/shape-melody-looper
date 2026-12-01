// node tests/v8sort-check.js
// The generator shuffles the 4 helper spawn directions with `.sort(() => rnd() - .5)`.
// The number and order of comparator calls (= RNG draws) depends on V8's sort algorithm,
// so a native port must reproduce it exactly. This file holds a reference port of the
// short-array path of V8's TimSort (CountAndMakeRun + BinaryInsertionSort) and checks it
// against the real Array.prototype.sort. The Swift port (ios/SMLCore/V8Sort.swift) is a
// line-for-line translation of v8sort() below.

function v8sort(a, cmp) {
  const n = a.length;
  if (n < 2) return a;
  // CountAndMakeRun(0, n)
  let run = 2;
  const desc = cmp(a[1], a[0]) < 0;
  let prev = a[1];
  for (let i = 2; i < n; i++) {
    const cur = a[i], o = cmp(cur, prev);
    if (desc ? o >= 0 : o < 0) break;
    prev = cur; run++;
  }
  if (desc) for (let lo = 0, hi = run - 1; lo < hi; lo++, hi--) { const t = a[lo]; a[lo] = a[hi]; a[hi] = t; }
  // BinaryInsertionSort(0, run, n)   (valid for n < 64, where V8 uses a single run)
  for (let start = run; start < n; start++) {
    let left = 0, right = start;
    const pivot = a[right];
    while (left < right) {
      const mid = left + ((right - left) >> 1);
      if (cmp(pivot, a[mid]) < 0) right = mid; else left = mid + 1;
    }
    for (let p = start; p > left; p--) a[p] = a[p - 1];
    a[left] = pivot;
  }
  return a;
}

if (require.main === module) {
  const mulberry = a => () => { a |= 0; a = a + 0x6D2B79F5 | 0; let t = Math.imul(a ^ a >>> 15, 1 | a); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296 };
  let bad = 0, total = 0;
  for (let seed = 1; seed <= 20000; seed++) {
    const base = [[1, 1], [1, -1], [-1, 1], [-1, -1]];
    const r1 = mulberry(seed), r2 = mulberry(seed);
    const native = base.slice(), mine = base.slice();
    let c1 = 0, c2 = 0;
    native.sort(() => (c1++, r1() - .5));
    v8sort(mine, () => (c2++, r2() - .5));
    total++;
    if (JSON.stringify(native) !== JSON.stringify(mine) || c1 !== c2) bad++;
  }
  console.log(`v8sort vs Array.prototype.sort: ${total - bad}/${total} identical (order and RNG draw count)`);
  process.exitCode = bad ? 1 : 0;
}
module.exports = { v8sort };
