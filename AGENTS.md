<!-- AGENTS.md -->
# AGENTS.md: guide for AI coding agents (and humans in a hurry)

This file tells you how to change **Shape Melody Looper** safely. Read it fully before editing. Deeper design rationale is in [ARCHITECTURE.md](ARCHITECTURE.md); user-facing behavior is in [README.md](README.md).

## 1. What this project is, in five lines

- A **single static file**, `index.html` (~45 KB): HTML + CSS + vanilla JS, no framework, no build, no dependencies.
- Input: audio (upload, YouTube via Piped, or built-in demo). Output: a canvas animation of a cube bouncing through a solid wall on every detected note.
- The layout is **generated per song** by a depth-first search with backtracking (diagonal bounces at one constant speed).
- The **audio clock** drives everything; the animation is a pure function of time plus a pre-built layout.
- Primary target: **iPhone Safari / home-screen web app**. Also desktop browsers.

## 2. Golden rules (do not break these)

1. **Stay single-file.** Do not split `index.html` into modules, add a bundler, or add `package.json` build steps. (Test tooling in `tests/` is fine; the shipped app stays one file.)
2. **No dependencies, no CDNs, no external scripts/fonts.** The only network calls are the YouTube/Piped ones and `i.ytimg.com` thumbnails. Don't add trackers or analytics.
3. **Never ship copyrighted audio or images.** The demo melody is synthesized at runtime; keep it that way.
4. **The layout invariants are sacred** (section 5). If a change could break one, add a check to the harness first.
5. **Audio is the clock.** Never drive animation time from `performance.now()` for anything that must line up with sound; use `getT()`.
6. **iOS audio unlock:** call `ensureAC()` *synchronously* inside the user-gesture handler, **before any `await`**. Every entry point already does this; keep it that way.
7. **Be honest about verification.** The YouTube path, real-device behavior and texture appearance have **not** been verified in a real browser. Don't claim they work; say what you ran.
8. **User-facing strings use typographic apostrophes** (`Couldn’t`, not `Couldn't`) and short, plain wording. Code, JSON and HTML syntax keep straight quotes.
9. **No `localStorage` outside try/catch.** Storage can be blocked (private mode) or full. Always wrap reads and writes, and render correctly when it comes back empty.
10. **Keep it fast.** Per-frame work must stay allocation-light (see section 8).

## 3. Repository map

```
index.html        the app
README.md         user docs
ARCHITECTURE.md   design + decisions
AGENTS.md         this file
iOS-port-plan.md  native port plan
tests/            Node harness, golden-file generator (golden.js) and fixtures
ios/              native SwiftUI port (see ios/README.md); SMLCore mirrors the generator/detector
.github/workflows/ios.yml  CI: Swift parity tests + unsigned .ipa
```

**Native port rule:** changes to `gen`, `build`, `analyze`, `pick`, `mulberry` or `DEF` must be mirrored in `ios/Sources/SMLCore`. Run `node tests/golden.js` and commit `tests/golden/`; CI fails if the Swift core no longer matches.

### Inside `index.html`

Search for the banner comments, which are stable anchors (line numbers drift):

| Banner | What lives there |
|---|---|
| `/* ---- home ---- */`, `/* ---- settings ---- */`, `/* ---- overlays ---- */` (CSS) | Styles. Safe-area vars `--sat/--sab/--sal/--sar` |
| `<canvas id="c">`, `#hud`, `#home`, `#sheet`, `#busy`, `#toast` | The five UI layers |
| `/* ---------- settings (saved on this device) ---------- */` | `DEF`, `S`, `saveS` |
| `/* ---------- state ---------- */` | Globals: `AC`, `buf`, `T`, `ALL`, `ev`, `actors`, `caves`, `pegs`, `parts`, … |
| `/* ---------- textures ---------- */` | `TH`, `wallTile`, `floorTile`, `customTile`, `refreshTex`, custom image picker |
| `/* ---------- audio analysis ---------- */` | `fft`, `analyze`, `pick` |
| `/* ---------- world: … ---------- */` | Grid helpers, `gen` (the DFS), `build` (main cube + helpers + events), `fire` |
| `/* ---------- audio playback ---------- */` | `ensureAC`, `play`, `getT`, `useAudio`, `rebuild` |
| `/* ---------- built-in demo melody ---------- */` | `makeDemo` (OfflineAudioContext) |
| `/* ---------- YouTube … ---------- */` | `getBases`, `ytSearch`, `dl`, `playYT` |
| `/* ---------- recent songs ---------- */` | `getRecent`, `remember`, `card`, `renderRecent` |
| `/* ---------- settings sheet ---------- */` | `CFG` (declarative UI), `changed`, `buildSheet` |
| `/* ---------- full screen / layout ---------- */` | `toggleFS`, `fit` |
| `/* ---------- wiring ---------- */` | Event handlers |
| `/* ---------- render ---------- */` | `frame()` |

## 4. Core concepts you must hold in your head

- **World units.** The view spans `330 / S.zoom` units across the *smaller* screen dimension. The cube is `S.size` units wide (`SQ = size/2` is its half-width). `U` is the **per-axis** speed (`S.speed`); diagonal speed is `U·√2`.
- **Actors.** `actors[0]` is the main cube. Others are helpers (`small: true`, half-width `SQ/3`). Each actor has `notes`, a generated state list `st`, and a time-indexed polyline `pts`.
- **Bounce = event.** On note *i*, an actor flips one velocity axis (`a = 0` flips x, `a = 1` flips y). A **peg** is placed beyond the cube's face on that axis; a **cave** rectangle covers the bounding box of the flight that led there.
- **Time → position:** `posAt(pts, t)` is linear interpolation (constant velocity per segment). That is exact because each segment is a straight diagonal at speed `U` per axis.
- **Events:** `ev` is sorted by time. The frame loop fires `ev[idx]` while `ev[idx].t <= t`. On loop wrap (`t < lastT − 0.2`) everything resets.
- **Closing hit:** the main cube gets one extra note at `T − 0.02` so it never needs to stop before the loop.

## 5. Invariants (must always hold after `build()`)

For every layout produced, for any song:

1. **No peg lies inside any cave rectangle** (overlap test with 0.5-unit epsilon; the tail cave is included).
2. **No cube's swept path overlaps any peg** (check the cube's square at dense time samples).
3. **Every flight segment has `|vx| = |vy| = U`** (within 0.5 units/s) for every actor. No segment stops.
4. `ev` is sorted by time, and `ev.length` equals the total number of notes across actors.
5. **Each peg is touched once** (one peg per event; pegs are never shared).
6. `build()` is **deterministic** for a given `(ALL, T, settings)`: it seeds from `ALL.length` and `T`. Helpers use the same RNG stream. Do not introduce `Math.random()` into generation (it is fine in particles).
7. `gen()` leaves the global stacks (`caves`, `pegs`, `SGm`, `PGm`) **exactly as it found them on failure** (it unwinds). Success appends exactly one cave and one peg per note.

## 6. Recipes

### Add a setting

1. Add the key and default to `DEF`.
2. Add an entry to `CFG` (range: `{k,l,min,max,st,f}`; options: `{k,l,opts:[[label,value],…]}`; text: `{k,l,text:1,ph}`). Add `b:1` if changing it must regenerate the layout.
3. If it needs a side effect, handle it in `changed(c)`.
4. Read it where it's used (`S.key`). Settings load via `Object.assign(S, saved)`, so old saves without your key still work.
5. Document it in the README settings tables.

### Add a wall texture

1. Add a branch in `wallTile(kind, base)` that draws a **128×128 seamless** tile using the passed base color. Make it wrap: nothing may depend on the tile edge.
2. Add `[Label, 'kind']` to the `wallTex` options in `CFG`.
3. Textures render in world space at **0.5 world units per tile pixel** (`pattern.setTransform` with scale `s*0.5`). Keep that convention or update both the wall and floor draw paths.

### Add a cave floor

Add a branch in `floorTile(kind)` (transparent 128×128 tile; it's drawn over black, clipped to cave rectangles) and an option in `CFG`.

### Add a cube style

Handle it in the "cubes" loop in `frame()` (`S.cube`), and add the option in `CFG`.

### Change generation

Read ARCHITECTURE.md §6–7 first. Then:

1. Run the harness (section 7) **before** your change to record baseline numbers.
2. Change `gen`/`build`.
3. Re-run. All invariant counts must stay 0 and speed errors 0; "notes played" on the fast and long-fast scenarios should not regress.
4. Keep `gen` all-or-nothing with full unwinding (invariant 7).

### Change the detector

`analyze` computes per-frame flux and dominant pitch; `pick(sens)` turns that into onsets. `pick` is cheap and re-runs when the sensitivity slider changes; `analyze` is not. Keep `analyze` independent of `S`.

## 7. Testing without a browser

There is no browser in most agent sandboxes, and the app is a single script, so the practical approach is a **stand-in environment**: run the real script text in Node with stubbed DOM/canvas, and export internals by appending a `return {...}` to the script string.

Recommended file: `tests/harness.js` (condensed from the harness used during development):

```js
// node tests/harness.js
const fs = require('fs');
let src = fs.readFileSync(__dirname + '/../index.html', 'utf8').match(/<script>([\s\S]*)<\/script>/)[1];
src += `;return{get S(){return S},build,frame,refreshTex,fit,
  setState:(h,t)=>{ALL=h;T=t;F=new Float32Array(10)},
  setPlay:(ac,r)=>{AC=ac;t0=0;ready=r;cam={x:0,y:0}},
  get:()=>({actors,ev,caves,pegs,U,SQ})}`;

const ctx = new Proxy({}, { get: (t, k) =>
  k === 'createPattern' ? () => ({ setTransform() {} }) :
  k === 'createRadialGradient' || k === 'createLinearGradient' ? () => ({ addColorStop() {} }) :
  (k in t) ? t[k] : () => {}, set: (t, k, v) => (t[k] = v, true) });
const canvas = () => ({ style: {}, width: 600, height: 600, getContext: () => ctx,
  addEventListener() {}, toDataURL: () => 'data:' });
const mk = () => new Proxy(function () {}, {
  get: (t, k) => k === 'style' ? {} :
    k === 'classList' ? { add() {}, remove() {}, toggle() {}, contains() { return false } } :
    k === 'children' ? [] : k === 'length' ? 0 : k === Symbol.toPrimitive ? () => 0 : mk(),
  set: () => true, apply: () => mk() });

Object.assign(global, { window: global, innerWidth: 800, innerHeight: 1200, devicePixelRatio: 3,
  requestAnimationFrame() {}, performance: { now: () => 0 },
  localStorage: { getItem: () => null, setItem() {}, removeItem() {} },
  matchMedia: () => ({ matches: false }), addEventListener() {},
  Image: class { set src(v) {} }, DOMMatrix: class { constructor(a) { this.a = a } },
  URL: { createObjectURL: () => 'x', revokeObjectURL() {} },
  document: { getElementById: id => id === 'c' ? canvas() : mk(),
    createElement: t => t === 'canvas' ? canvas() : mk(), addEventListener() {},
    documentElement: mk(), hidden: false } });
Object.defineProperty(global, 'navigator', { value: { userAgent: 'iPhone', platform: 'iPhone',
  maxTouchPoints: 5, standalone: false }, configurable: true });

const out = new Function(src)();
const hit = (a, b) => a[0] < b[2] - .5 && a[2] > b[0] + .5 && a[1] < b[3] - .5 && a[3] > b[1] + .5;
const song = (n, a, b) => { let t = .3, h = []; for (let i = 0; i < n; i++) { t += a + Math.random() * (b - a); h.push({ t, f: 440, hue: i * 37 % 360 }) } return [h, t + 1] };

for (const [label, n, a, b, helpers] of [['medium', 60, .25, .6, 2], ['fast+helpers', 200, .04, .12, 2], ['long fast', 900, .04, .2, 3]]) {
  out.S.helpers = helpers; const [h, T] = song(n, a, b); out.setState(h, T);
  if (!out.build()) { console.log(label, 'BUILD FAILED'); process.exitCode = 1; continue }
  const { actors, ev, caves, pegs, U } = out.get();
  let pegInCave = 0, overlap = 0, badSpeed = 0;
  for (const p of pegs) for (const c of caves) if (c.t < Infinity && hit(p.r, c.r)) pegInCave++;
  for (const A of actors) for (let j = 0; j < A.pts.length - 1; j++) {
    const P = A.pts[j], Q = A.pts[j + 1], d = Q.t - P.t; if (d < 1e-6) continue;
    if (Math.abs(Math.abs((Q.x - P.x) / d) - U) > .5 || Math.abs(Math.abs((Q.y - P.y) / d) - U) > .5) badSpeed++;
    const m = Math.max(2, Math.ceil(d / .01));
    for (let q = 0; q <= m; q++) { const x = P.x + (Q.x - P.x) * q / m, y = P.y + (Q.y - P.y) * q / m;
      if (pegs.some(pg => hit([x - A.sq, y - A.sq, x + A.sq, y + A.sq], pg.r))) { overlap++; break } } }
  console.log(label.padEnd(14), `${n} notes -> ${ev.length} played, helpers: ${actors.length - 1}`,
    `| pegInCave ${pegInCave} | cubeOverlapsPeg ${overlap} | badSpeed ${badSpeed}`);
  if (pegInCave || overlap || badSpeed) process.exitCode = 1;
}
// smoke-render every texture/floor/cube combination
let errs = 0;
for (const wallTex of ['plain', 'bricks', 'tiles', 'dots', 'stripes', 'stone', 'custom'])
  for (const floorTex of ['black', 'grid', 'dots', 'stars']) for (const cube of ['outline', 'solid', 'glass']) {
    Object.assign(out.S, { wallTex, floorTex, cube });
    try { out.refreshTex(); out.fit(); for (const t of [.5, 3, 9]) { out.setPlay({ currentTime: t }, true); out.frame(16) } }
    catch (e) { errs++; console.log('render error', wallTex, floorTex, cube, e.message) } }
console.log('render errors:', errs); if (errs) process.exitCode = 1;
```

**What this proves:** the generator's invariants hold, and no render path throws. **What it does not prove:** that anything *looks* right, that audio decoding works, that the YouTube path works, or that anything works on a real iPhone. State that explicitly in your report.

Randomized songs make single runs noisy; run it several times when touching generation, and compare *distributions*, not single numbers.

## 8. Performance budget

- **Per frame (60 Hz):** cull caves/pegs by screen bounds before drawing; at most ~4500 particles (`parts` is capped in `fire`); no per-frame object churn beyond the small `vc` array and per-actor `posAt` results.
- **Glow** uses additive blending and `shadowBlur` on cubes. It is the first thing to gate behind `S.glow` when adding effects.
- **Canvas resolution** is `min(devicePixelRatio, S.res)`. Never ignore `S.res` when sizing the canvas.
- **Build time** for a 900-note song was well under a second in tests; keep `gen` limits proportional to note count (`60000 + 400·n` steps for the main cube; `2500 + 250·n` per helper attempt).
- **Analysis** is O(frames · N log N) on the main thread. Don't add more work to it without moving it to a Worker.

## 9. Common pitfalls (each has bitten before)

- **`await` before `ensureAC()`** in a click handler: on iOS the audio context then stays suspended.
- **`touchmove` is globally prevented** (to stop rubber-banding). Any scrollable area **must** carry the `.scroll` class (`#home`, `#sb` already do) or it won't scroll on iOS.
- **Don't use `100vh`** for full-height UI on iOS (the URL bar breaks it). Use `inset:0` + `position:fixed`, and `dvh` only with a `vh` fallback (see `.pn`).
- **Canvas transform:** `frame()` sets `g.setTransform(cv.width/CW, 0, 0, cv.height/CH, 0, 0)`. Everything is then drawn in CSS pixels. Pattern transforms (`setTransform`) are applied in that same space.
- **Grid deletion assumes LIFO.** `gDel` pops only if the id is last in a cell, and `undo` pops `caves`/`pegs`. Never reorder or insert into those arrays out of stack order during `gen`.
- **`S` is reassigned** on Reset (`S = Object.assign({}, DEF)`). Don't capture `S` in a long-lived closure; read the global at call time.
- **Rebuild while playing** (`rebuild`) swaps `actors/caves/pegs/ev` instantly. Anything holding references to the old arrays goes stale.
- **`pick()` depends on global `T`**; set `T` before calling it.
- **Piped responses vary.** Treat every field as optional (`||`, filters) and keep the multi-server fallback. A failing server must never throw past `playYT`'s loop unless flagged `fatal`.
- **Typographic apostrophes in JS string literals** are fine (they're just characters). Straight quotes in HTML attributes and JSON stay straight.
- **A comment in `build()` says helpers live "for one short burst"**; they actually live up to 120 notes. Fix the comment if you touch that block.

## 10. Style

- Plain ES2020, no transpilation, no optional chaining required for Safari 15 compatibility (it's supported, but keep syntax conservative).
- Compact but readable: short helper functions, banner comments between sections, comments that explain *why*.
- Prefer small pure functions for anything testable (`gen`, `pick`, `posAt`). DOM access stays in the wiring/render layers.
- Keep CSS in the single `<style>` block, using the existing variables (`--acc`, `--glass`, `--line`, safe-area vars).
- Minimum tap target 44 px.

## 11. Definition of done for a change

- [ ] `index.html` still loads with no console errors (or, at minimum, the harness runs clean).
- [ ] Harness invariants all zero; fast/long scenarios not worse.
- [ ] New settings are in `DEF`, `CFG`, README tables.
- [ ] No new network destinations, no new dependencies.
- [ ] iOS considerations checked: gesture-sync audio, `.scroll`, safe areas, no `100vh`.
- [ ] README/ARCHITECTURE updated if behavior or structure changed.
- [ ] Your report separates **verified** (what you ran) from **assumed** (what you didn't).

## 12. Things not to do

- Don't add a service worker, manifest, or build tooling without discussing it (they are on the roadmap but affect deployment).
- Don't "fix" fast-song note dropping by letting cubes pass through pegs or overlap caves. Fix it with helpers or spacing, preserving the invariants.
- Don't hardcode a single YouTube server; instances die.
- Don't add background network polling.
- Don't store audio data in `localStorage`.
- Don't claim YouTube, texture appearance, or iOS behavior was tested if it wasn't.

## 13. Handy numbers

| Thing | Value |
|---|---|
| FFT size / hop | 2048 / 512 samples |
| Onset min gap (detector) | 50 ms |
| Default min spacing (generator) | 100 ms (retries ×1.4, ×2, ×3, ×4.5) |
| Cube half-width `SQ` | `size/2` (default 11) |
| Peg thickness / length | `7·size/22` / `26·size/22` |
| Helper size | 1/3 of the cube |
| Helper lifetime cap | 120 notes per burst; idle gap > 0.8 s ends a burst |
| Closing hit | `T − 0.02` s |
| Max song length | 720 s |
| Particle cap | 4500 |
| View span | `330 / zoom` units |
| Texture scale | 0.5 world units per tile pixel |