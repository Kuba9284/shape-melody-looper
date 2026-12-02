<!-- ARCHITECTURE.md -->
# Architecture

How Shape Melody Looper works and why it is built this way. Companion docs: [README.md](README.md) (usage), [AGENTS.md](AGENTS.md) (editing rules), [iOS-port-plan.md](iOS-port-plan.md) (native plan).

## Contents

1. [Goals and non-goals](#1-goals-and-non-goals)
2. [System overview](#2-system-overview)
3. [Lifecycle](#3-lifecycle)
4. [Data model](#4-data-model)
5. [Audio analysis](#5-audio-analysis)
6. [World generation](#6-world-generation)
7. [Helper cubes](#7-helper-cubes)
8. [Timing model](#8-timing-model)
9. [Rendering pipeline](#9-rendering-pipeline)
10. [Textures](#10-textures)
11. [Settings system](#11-settings-system)
12. [YouTube subsystem](#12-youtube-subsystem)
13. [UI, iOS and PWA behavior](#13-ui-ios-and-pwa-behavior)
14. [Performance](#14-performance)
15. [Invariants and testing](#15-invariants-and-testing)
16. [Decision log](#16-decision-log)
17. [Known limitations and sharp edges](#17-known-limitations-and-sharp-edges)
18. [Extension points](#18-extension-points)

---

## 1. Goals and non-goals

**Goals**

- Any song → a satisfying "bouncing square" visualization with **exact beat sync**.
- **Constant speed**, **no stopping**, **no overlap**: the cube never flies through a peg, every peg is touched once.
- **Layout generated per song**, deterministic for the same input.
- Works as a **single static file**, usable on a phone, full screen on iOS.
- Easy to change look (colors, textures, glow) without touching generation.

**Non-goals (for now)**

- Seeking/scrubbing, live microphone input, MIDI import, multiplayer.
- Perfect transcription. Detection is a heuristic, not music-information-retrieval research.
- Shipping or bundling any copyrighted audio.

## 2. System overview

```mermaid
flowchart LR
  subgraph Sources
    U[Upload file] --> D
    Y[YouTube via Piped] --> D
    M[Demo melody] --> D
  end
  D[decodeAudioData / AudioBuffer] --> A[analyze: spectral flux + pitch]
  A --> P[pick: onsets with time and pitch]
  P --> B[build: layout generator]
  B --> L[(caves, pegs, actors, events)]
  D --> PL[AudioBufferSource loop]
  PL --> C[AudioContext clock]
  C --> R[frame loop]
  L --> R
  S[(Settings in localStorage)] --> B
  S --> R
  R --> V[Canvas 2D]
```

Everything is in one script. There is no module system; sections are separated by banner comments. Global state is deliberate: it keeps the hot loop simple and the file small.

**Layers**

| Layer | Code | Responsibility |
|---|---|---|
| UI shell | HTML/CSS + wiring | Menu, HUD, settings sheet, overlays, toasts |
| Sources | `useAudio`, `playYT`, `makeDemo`, file handlers | Get an `ArrayBuffer`/`AudioBuffer` |
| Analysis | `analyze`, `pick` | Audio → timed note list |
| World | `gen`, `build`, grid helpers | Notes → caves, pegs, actors, events |
| Playback | `play`, `getT`, WebAudio graph | Looping sound and the clock |
| Render | `frame` | Time → pixels |
| Persistence | `S`, `saveS`, recents, custom image | `localStorage` |

## 3. Lifecycle

```mermaid
sequenceDiagram
  participant User
  participant UI
  participant Audio as AudioContext
  participant Gen as build()
  participant Loop as frame()
  User->>UI: tap song / upload / demo
  UI->>Audio: ensureAC() (inside the gesture)
  UI->>UI: busy overlay
  UI->>Audio: decodeAudioData
  UI->>UI: analyze() then pick(S.sens)
  UI->>Gen: build()
  Gen-->>UI: actors, caves, pegs, ev (or failure)
  UI->>Audio: play(): source.loop = true, t0 = currentTime
  UI->>UI: hide home, show HUD
  loop every animation frame
    Loop->>Audio: t = (currentTime - t0) mod T
    Loop->>Loop: fire events with ev[i].t <= t
    Loop->>Loop: draw world at time t
  end
  User->>UI: back / restart / settings
```

**Boot:** read settings → build settings sheet → render recents → `fit()` canvas → start `requestAnimationFrame` (draws black until a song is ready).

**Entry points** (`useAudio(input, name)` is the single funnel): upload, drag-and-drop, demo, YouTube. Each calls `ensureAC()` synchronously first.

**Failure model:** errors carrying `fatal: 1` are user-readable ("longer than 12 minutes", "not enough notes", "couldn't fit a layout") and shown as-is. Anything else gets a generic message appropriate to the source.

**Leaving:** `leave()` stops the source, releases the wake lock, shows the home screen. Audio buffers and the last analysis (`F`, `PF`) are kept, so changing sensitivity at the menu doesn't re-analyze.

## 4. Data model

All geometry is in **world units**. `+x` right, `+y` down (canvas convention). The origin is where the main cube starts.

```js
// onset
{ t: seconds, f: Hz, hue: 0..360 }            // from pick()

// rectangles are [x0, y0, x1, y1]
caves[i] = { r, t, hue, sm }   // carved area for one flight; t = time the cube arrives at its peg; sm = belongs to a helper
pegs[i]  = { r, t, hue, sm }   // the small bounce marker

actor = {
  sq,              // half-width (SQ for main, SQ/3 for helpers)
  pw, ph,          // peg thickness and length for this actor
  notes,           // onsets this actor plays
  small,           // helper flag
  st,              // generator node list (see below)
  pts,             // [{t,x,y}] polyline: position at each note time (+ start, + end)
  spawnT, endT,    // visibility window
  pulse, fh,       // flash animation state and hue
  mp               // helpers: spawn point
}

ev[i] = { t, a, hue, cx, cy, nx, ny }
// time, actor index, color, contact point on the peg's face, outward normal (for particles)
```

**Generator node** (`st[i]`): position and velocity signs at the start of flight *i* (`x, y, sx, sy`), time `tp`, option order `opts` (which axis to try first), progress `oi`, a check flag `chk` and result `segOK`, plus after commit: ids `cid/pid`, rects `seg/peg`, chosen axis `a`, the old velocity sign `sg`, and `hue`.

**Spatial grids:** `SGm` (caves) and `PGm` (pegs) are `Map`s from cell key to a list of ids; cell size `GC = 64`. They support insertion, LIFO deletion, and rectangle queries.

**Constants** (defaults): `U = 250` units/s per axis, `SQ = 11`, `PW = 7`, `PH = 26`. Helper factor = 1/3.

## 5. Audio analysis

Implemented in `analyze(buffer)` (heavy, once per song) and `pick(sens)` (cheap, re-run when sensitivity changes).

**Per frame** (window 2048, hop 512, Hann window, mono mix-down):

1. FFT (iterative radix-2, in place).
2. Magnitude `m_k` for bins up to 5 kHz. Compress: `c_k = ln(1 + 10·m_k)`.
3. **Spectral flux** `flux = Σ_k max(0, c_k − c_k_prev)` (half-wave rectified difference).
4. **Dominant frequency:** the strongest bin between 80 Hz and 2 kHz.
5. After all frames, normalize flux by its **95th percentile**.

**Peak picking** (`pick`):

- Frame `i` is an onset candidate if its flux is the maximum within ±3 frames.
- Threshold: `flux[i] ≥ mean(flux[i−10..i+10]) + d`, with `d = 0.55 − 0.5·sens` (so sensitivity 0 → 0.55, 1 → 0.05).
- Time: `t = (i·hop + N/2)/sampleRate − 0.02` (center of the window, minus a small attack-lead).
- Reject if closer than **50 ms** to the previous onset, or outside `[0.05, T − 0.2]`.
- **Pitch:** dominant frequency at frame `i+2` (just after the attack settles) → pitch class `12·log2(f/261.63) mod 12` → hue = class/12·360.

**Why this approach:** it needs no models or libraries, runs in pure JS in a couple of seconds for a typical song, and works acceptably for clear melodic/percussive audio. It misses soft onsets and over-triggers on noisy mixes; the sensitivity slider is the escape hatch.

**Cost:** frames ≈ `duration·sampleRate/512`. A 4-minute song is about 20k FFTs of 2048 points, on the main thread. A Worker is on the roadmap.

## 6. World generation

This is the heart of the project, and it was **rewritten once** (see the [Decision log](#16-decision-log)).

### 6.1 Idea

Following the "bouncing square" format: a cube moves **diagonally** at constant speed `U` per axis. At each note time it **flips one axis** (bounce). The bounce position is wherever the cube is at that instant, so timing is exact *by construction*: there is nothing to solve for distance. The unknown is only **which axis to flip at each note**, a binary choice. The map is then built around the resulting path.

### 6.2 State machine (DFS with backtracking)

For node *d* (the *d*-th note), the cube starts at `(x, y)` with velocity signs `(sx, sy)` at time `tp`, and the note is at time `t`:

```
dt   = t − tp
end  = (x + sx·U·dt,  y + sy·U·dt)
seg  = bounding box of the flight, expanded by the cube's half-width      // the "cave" rectangle
```

1. **Flight check (once per node):** `seg` must not overlap any existing **peg**. If it does, this node is dead → backtrack.
2. For each axis option in `opts` order (the preferred axis is swapped with probability `S.turn`):
   - Build the **peg**: a thin rectangle just beyond the cube's face on that axis at `end` (thickness `pw`, length `ph`).
   - Reject if the peg overlaps any existing **cave**, or overlaps this node's own `seg`.
   - Otherwise **commit**: push cave and peg (and index them in the grids), record the choice, and create node *d+1* with the flipped velocity sign.
3. If no option works, **unwind** node *d−1* (pop its cave and peg) and continue from its next option.

A step counter bounds the work. On exceeding `limit`, the generator **unwinds everything it added** and fails cleanly.

**Overlap tests** shrink both rectangles by 0.5 units so exact touching (which is what a bounce *is*) doesn't count.

### 6.3 Why the invariants hold

- A peg never lies inside a cave: every new peg is tested against all earlier caves, and every new cave (flight) is tested against all earlier pegs. The two checks together cover both insertion orders.
- The cube never overlaps a peg: its swept area is inside `seg`, and `seg` is verified against all existing pegs; pegs created *later* are checked against `seg` as caves.
- Constant speed: positions are `x + s·U·dt`; nothing else moves a cube.

### 6.4 Fallbacks and the closing hit

- `build()` tries minimum-note-spacing multipliers `[1, 1.4, 2, 3, 4.5] × S.gap`. The first that yields a successful main path wins. Notes closer than the spacing to the previous main note are *leftovers* (offered to helpers).
- A **closing hit** at `T − 0.02` is appended for the main cube so the last flight ends right at the loop point; afterwards the cube keeps flying until `T`, and that tail gets its own cave rectangle (and grid entry) so helpers can't sit in it.

### 6.5 Complexity

Each step queries a handful of grid cells. Typical runs use few more steps than notes; dead ends are local (a bounce that collides with a nearby earlier peg), so backtracking is shallow. In tests, a 900-note song builds in well under a second, including helpers.

### 6.6 Determinism

`SEED = ALL.length·7919 + round(T·1000)`; the generator's RNG is `mulberry32` seeded from `SEED + round(mul·1000)`. Same song and settings → same layout. (Particles use `Math.random()`.)

## 7. Helper cubes

**Why:** the main cube needs room between bounces. Notes closer than `S.gap` can't all be hit by one cube. Rather than drop them, **helpers** (cubes at 1/3 size, so their caves and pegs are small) take them.

**Assignment** (inside `build`, after the main path succeeds):

1. Leftover notes in time order are dealt to **slots** (at most `S.helpers`). A note extends an existing slot's current **burst** if it is at least `mg` after that slot's last note, at most 0.8 s after it, and the burst has fewer than 120 notes.
2. Otherwise the note starts a **new burst** in a free slot (a slot is free if idle > 0.8 s or its burst is full), creating a new slot if allowed.
3. Notes that fit nowhere are dropped.

**Generation per burst:** same `gen`, with the helper's smaller `sq/pw/ph`, run **after** the main path. It sees the main cube's caves and pegs through the shared grids, so all the invariants cover both. Since only helper pegs are new, only helper constraints can fail.

**Spawn search:** a helper needs a start point whose first flight avoids the main cube's pegs. Trying to start *on* the main cube usually fails: the main cube's pegs line its corridor. The search tries, for lead times 0.2 s and 0.4 s before the first note: first the main cube's own position (a "split off"), then up to 11 random points 50–140 units away (open wall space where the helper will dig its own tunnel), each with the four diagonal directions in random order. If the whole burst won't fit, it retries with 60 %, 30 %, then 10 and 4 notes.

**Lessons** (measured on synthetic fast songs; main cube alone ≈ 113/200 notes):

- Capping burst length at 20 notes made things *worse*: each new spawn landed back in the crowded corridor.
- Long-lived helpers fly off into fresh space and succeed. Spawning in open space, instead of on the main path, took coverage to ~197–200/200 (fast) and ~855–889/900 (long fast).

**Visibility window:** `spawnT … endT = lastNote + 0.3 s`. During the first 0.15 s the helper scales in; for the last 0.3 s it scales out.

## 8. Timing model

- **Clock:** `getT() = ((AC.currentTime − t0) mod T + T) mod T`, where `t0` is `currentTime` when the looping `AudioBufferSourceNode` started. Because `loop = true` on a buffer of length `T`, this tracks the audible position without drift.
- **Pause:** `AudioContext.suspend()` freezes `currentTime`, so the animation freezes with the sound. `dt` is also forced to 0 while paused, so particles stop.
- **Events:** each frame, `while (ev[idx].t <= t) fire(idx++)`. Frames run at the display rate, so a visual hit can be up to one frame late relative to audio. Positions are computed from `t`, not accumulated, so there is no drift.
- **Loop wrap:** if `t < lastT − 0.2`, call `reset(true)`: clear particles, rewind `idx`, snap the camera to the origin. A 0.15 s fade-to-black at both ends hides the snap, since the cube's end position doesn't equal its start.
- **Closing hit at `T − 0.02`:** guarantees the final bounce is crossed in a frame before wrap.
- **No latency compensation yet:** `AudioContext.outputLatency`/`baseLatency` are ignored; Bluetooth output can make visuals lead sound. A user-adjustable offset is planned.

## 9. Rendering pipeline

Single 2D canvas. Each frame (all coordinates in CSS pixels; the context is pre-scaled by `canvasPixels / cssPixels`):

1. Clear to black. Update camera: exponential follow, `k = 1 − e^(−8·dt)`.
2. **Wall:** fill with the theme color; if a wall texture is active, fill again with the pattern, transformed to world space (§10).
3. **Collect visible caves** (cull by screen bounds ±60 px).
4. **Edge glow** (if glow is on): for each visible cave, three stroked rectangles with decreasing width and increasing alpha, additive (`lighter`) blending, in the wall's light color, or the peg's hue once the cube has reached that peg (with a short flash). This runs **before** the black fill so the cave covers the *inner* half of the glow; internal edges between overlapping cave rectangles are hidden the same way.
5. **Caves:** fill visible cave rectangles black.
6. **Floor texture:** if set, clip to the union of visible cave rectangles and fill with the floor pattern.
7. **Pegs:** halo (additive) + solid rectangle; brighter and flashing after being hit.
8. **Particles:** update (drag `e^(−3dt)`, fade `(1−age/life)^0.8`), additive halo pass, then solid pass.
9. **Cubes:** helpers first (cyan), main last (yellow). Style: outline / solid / glass. Glow via `shadowBlur`; flash via a translucent fill and thicker stroke on hit.
10. **Loop fade overlay**, HUD auto-hide check.

**Scale:** `s = min(W, H) / (330 / zoom)` pixels per world unit. Wall/floor patterns use `s · 0.5` (see §10).

**Particles** spawn at the peg's contact point with velocity along the outward normal plus noise; count scales with `S.parts`, and helper hits use fewer, smaller particles. A global cap of 4500 drops the oldest.

## 10. Textures

**Wall tiles** are 128×128 canvases generated on demand by `wallTile(kind, baseColor)`:

| Kind | Construction |
|---|---|
| plain | solid color (no pattern drawn) |
| bricks | dark mortar fill; 4 rows × 2 bricks with per-brick shade variation and half-brick offset on alternate rows |
| tiles | 2×2 bevelled tiles (light top/left edge, dark bottom/right edge, slight per-tile shade) |
| dots | offset grid of lighter dots |
| stripes | diagonal stripes; period 64 px horizontally so the 128 px tile wraps cleanly |
| stone | soft dark blotches (radial gradients) + 520 random 1–3 px speckles |

**Floor tiles** are transparent canvases (`grid`, `dots`, `stars`), drawn over black.

**Custom image:** center-cropped square → 256×256 JPEG (kept in `localStorage`) → drawn into a 256×256 tile as a **mirrored 2×2** (each quadrant flipped so edges match) → multiplied with the wall color at 35 %.

**World-space mapping:** every tile pixel represents **0.5 world units** (128 px ↔ 64 units; the custom 256 px tile ↔ 128 units). The pattern's transform is `translate(W/2 − cam.x·s, H/2 − cam.y·s) · scale(s·0.5)`, recomputed each frame via `CanvasPattern.setTransform` and `DOMMatrix`. If either is unavailable, textures silently disappear (plain color only).

**Cache policy:** patterns are rebuilt in `refreshTex()` whenever wall color, wall texture, floor texture, canvas size (`fit()`), or the custom image changes. They are not cached across such changes (tile generation is cheap).

## 11. Settings system

- **State:** `S = {...DEF, ...JSON.parse(localStorage['sml.s'])}`. Missing keys fall back to defaults, so adding settings is backward compatible.
- **UI:** generated from the `CFG` array (sections as `['Title']`, controls as objects). Types: range (`min/max/st`), segmented options (`opts`), text (`text:1`), custom image row (`img:1`).
- **Change handling:** `changed(c)` saves, runs side effects (volume, canvas size, textures, instance list cache), and, for controls with `b:1`, schedules a **debounced rebuild** (350 ms): re-pick onsets with the current sensitivity and regenerate the layout while audio keeps playing.
- **Rebuild failure:** if no layout fits, the player stops drawing (`ready=false`) and a toast says why; the next change tries again.
- **Reset:** `S = {...DEF}` (reassigns the global), saves, refreshes UI and layout. The custom image is intentionally kept.

## 12. YouTube subsystem

```mermaid
sequenceDiagram
  participant UI
  participant Inst as piped-instances list
  participant P as Piped servers
  UI->>Inst: GET instance list (4 s timeout, optional)
  Inst-->>UI: api_url entries
  Note over UI: order: your server, live list, built-in fallbacks
  UI->>P: search?q=...&filter=videos (4 servers in parallel, Promise.any)
  P-->>UI: items
  UI->>P: streams/{id} on server i
  P-->>UI: audioStreams[]
  UI->>P: GET chosen audio url (progress via ReadableStream)
  P-->>UI: bytes
  UI->>UI: decodeAudioData, then the normal pipeline
```

- **Discovery:** `getBases()` builds and caches the server list; changing the custom server clears the cache.
- **Search:** servers are raced in groups of four. Results are filtered to `type === 'stream'` with 20 s ≤ duration ≤ 720 s, and the 11-character video id is parsed from the item URL.
- **Audio selection:** among streams with a URL and not video-only, prefer MP4/M4A (widest `decodeAudioData` support, including Safari), pick the bitrate closest to 128 kbps.
- **Download:** `fetch` + `ReadableStream` with a progress bar when `content-length` is available.
- **Retry policy:** up to 7 servers in order. A non-fatal failure (server error, decode failure) moves to the next server; a `fatal` error (e.g., duration > 12 min, no notes) stops immediately.
- **Assumptions to verify:** that the instance list endpoint returns JSON objects with `api_url`, that stream URLs are CORS-readable from a browser, and that the field names used (`audioStreams`, `mimeType`, `format`, `bitrate`, `videoOnly`, `uploaderName`, `uploader`, `duration`) match current Piped responses. **None of this could be tested in the build environment.**
- **Legal:** see README. Treat this subsystem as optional and removable (it is self-contained: `PIPED` … `playYT`, plus the search form handler).

## 13. UI, iOS and PWA behavior

- **Layers (z-index):** canvas → HUD (5) → home (10) → settings sheet (20) → busy overlay (30) → toast (40).
- **Canvas sizing:** `fit()` sizes the canvas to the window (or to a centered square for 1:1), caps backing resolution at `min(devicePixelRatio, S.res)`, and recomputes textures. It runs on `resize`, `orientationchange` (delayed 250 ms) and `visualViewport.resize`.
- **Safe areas:** `viewport-fit=cover` + CSS `env(safe-area-inset-*)` variables pad the HUD, home screen, toast and sheet; the canvas itself extends under the status bar and home indicator (`black-translucent` status bar).
- **Installed web app:** `apple-mobile-web-app-capable`, title and a PNG `apple-touch-icon` (inline data URI). `navigator.standalone` / `display-mode` detection hides the full-screen buttons; otherwise iOS shows an install tip.
- **Touch policy:** a global non-passive `touchmove` handler cancels scrolling except inside `.scroll` elements (`#home`, `#sb`); `gesturestart` is cancelled (no pinch zoom); `user-scalable=no` and `touch-action` rules back this up. Inputs use 16 px font to avoid iOS focus-zoom.
- **Audio on iOS:** `ensureAC()` creates/resumes the context synchronously in each gesture handler and requests the `playback` audio session if `navigator.audioSession` exists.
- **Wake lock:** requested on play, re-requested on `visibilitychange`, released on leave.
- **HUD:** auto-hides 3.2 s after the last interaction (not while paused or while settings are open); tapping the canvas toggles it.
- **No service worker/manifest yet:** offline cold-start and richer install metadata are roadmap items (they change deployment, so they were deferred).

## 14. Performance

| Cost | Where | Notes |
|---|---|---|
| Analysis | main thread, once per song | ~O(duration) FFTs; seconds for long songs; Worker candidate |
| Build | main thread, per settings change | well under 1 s on 900-note synthetic songs; debounced |
| Frame | main thread, 60 Hz | cull to visible caves/pegs; ≤ 4500 particles; additive passes only when glow is on |
| Memory | `AudioBuffer` + analysis arrays | 12-minute cap keeps decode memory sane |

**Knobs** if a device struggles: sharpness → 1×, glow off, particles low, larger min spacing.

Known hotspots: `shadowBlur` on cubes; the additive halo passes for pegs and particles; texture pattern fills across the full screen (one extra full-screen fill when a wall texture is on).

## 15. Invariants and testing

The invariants are listed in [AGENTS.md §5](AGENTS.md#5-invariants-must-always-hold-after-build). The recommended harness ([AGENTS.md §7](AGENTS.md#7-testing-without-a-browser)) runs the real script in Node with stubbed DOM/canvas and checks:

- no peg inside a cave, no cube overlapping a peg, exact per-axis speed,
- notes played with and without helpers on dense synthetic songs,
- no exception when rendering every texture × floor × cube combination.

Results during development: invariants were zero across medium, brisk, fast, long-fast and trill songs; helpers raised a dense 200-note test from ≈113 to 197–200 notes played and a 900-note stress test from ≈560–690 to ≈855–889.

**Not covered by automated checks:** visual appearance, audio decoding, onset-detection accuracy on real music, the YouTube path, real-device behavior, and sustained frame rate.

### 15.1 Native port parity tests

The iOS port (`ios/`) treats this script as its specification. `tests/golden.js` runs the real script in Node and writes golden JSON for 13 layouts plus the RNG, the V8 sort order and the detector; `ios/Tests/SMLCoreTests` must reproduce them. Consequence for web changes: if you change `gen`, `build`, `analyze`, `pick` or the RNG, re-run `node tests/golden.js`, commit the changed `tests/golden/`, and port the change to `ios/Sources/SMLCore`, or the iOS CI job fails.

## 16. Decision log

Short ADR-style entries.

**ADR-1: Single static file.** *Why:* trivial hosting (GitHub Pages), easy to paste/review, no toolchain on a phone-first project. *Cost:* one long file; mitigated by banner comments and AGENTS.md. *Revisit if:* contributors need module boundaries or a test runner in-tree.

**ADR-2: Diagonal bounces with DFS and backtracking (replacing free-floating walls).** *History:* the first design placed colored blocks and flew the cube in arbitrary directions until it hit one, with each block touched once, constant speed and no overlap as goals. Under dense notes this failed repeatedly: the cube trapped itself in pockets of its own walls, walls overlapped earlier paths, and fixes (lookahead, shrinking walls, speed scaling, letting touched walls become non-solid) either dropped notes or broke the "never fly over a shape" requirement. *Decision:* adopt the formulation of the original videos and quasar098/midi-playground. Timing is exact by construction and the only choice is the bounce axis, so the problem becomes a small constraint-satisfaction search. *Result:* all invariants hold by construction; build is fast.

**ADR-3: Conservative bounding-box collision.** Flights are tested as bounding boxes (not exact diagonal sweeps). *Why:* simpler, faster, and it makes the drawn cave (union of boxes) consistent with the test, so a peg can never appear inside black. *Cost:* some valid paths are rejected, slightly more backtracking.

**ADR-4: Helper cubes instead of dropping fast notes.** *Why:* the main cube physically can't bounce faster than its geometry allows. *Design:* small cubes with their own caves/pegs, generated after the main path against the shared grids; long-lived; spawned in open space. See §7 for the dead ends.

**ADR-5: Constant speed everywhere.** Every cube moves at exactly `U` per axis for the whole song. *Why:* an earlier request for "consistent speed", and it makes sync exact. Speed is a user setting rather than adaptive per song.

**ADR-6: Piped for YouTube.** *Why:* the only practical browser-only route; no API key required. *Cost:* unreliable third-party servers, legal sensitivity, untestable offline. *Mitigation:* multi-server fallback, user-supplied server, clear README warnings, self-contained code that is easy to remove.

**ADR-7: Canvas 2D, not WebGL.** *Why:* the scene is rectangles, simple patterns and a few thousand particles; Canvas 2D is enough and far simpler. *Revisit if:* glow cost or particle counts need GPU instancing (the native plan assumes Metal).

**ADR-8: Procedural textures + one custom image.** *Why:* zero asset weight, theme-tinted, easy to extend. The custom image is mirrored-tiled so any photo tiles without seams.

**ADR-9: Settings in `localStorage`, UI generated from a config array.** *Why:* adding a setting is a 2-line change; stored JSON merges over defaults so versions are compatible.

**ADR-10: Full-screen via Add to Home Screen on iPhone.** *Why:* it is the only supported path (Fullscreen API isn't available for pages on iPhone). The app detects standalone mode and shows the install tip otherwise.

## 17. Known limitations and sharp edges

- Real-device behavior untested (see README).
- Detection quality varies; no tempo/beat tracking or source separation.
- No seeking: the layout is generated against a fixed timeline.
- `analyze` blocks the UI thread.
- A/V latency isn't compensated.
- Notes below the spacing threshold are lost if helpers can't absorb them. Heavy trills (tens of notes per second) lose more.
- Settings changes marked ↻ rebuild the layout under a playing song; positions jump.
- Helpers can fail to spawn in cramped layouts; the retry ladder (shorter bursts) then drops the rest silently.
- The Piped instance list and API shapes are assumptions; static fallbacks go stale.
- `build()` comment says helpers live "one short burst"; actual cap is 120 notes (comment is stale).
- Tail cave after the closing hit is only ≈20 ms of flight; it exists so grid queries stay correct, not for visuals.
- No automated visual regression tests.

## 18. Extension points

| Want to add | Where | Notes |
|---|---|---|
| New wall texture / floor | `wallTile` / `floorTile` + `CFG` | Must tile seamlessly in 128 px |
| New color theme | `TH` + `CFG` | `[wallColor, edgeGlowColor]` |
| New cube/peg skin | cubes loop / pegs loop in `frame` | Keep draw order |
| MIDI input | new source producing `ALL = [{t,f,hue}]` | Skip `analyze`/`pick`; pitch → hue = `(f→pitch class)/12·360` |
| Latency offset | `getT()` | Subtract a user offset (seconds) |
| Worker analysis | `analyze` | Pure function of `Float32Array` mono samples, sample rate |
| Share a layout | `SEED`, `S`, song id | Generation is deterministic |
| Different bounce rules | `gen` | Preserve unwinding and invariants; update the harness |
| Service worker / manifest | new files next to `index.html` | Changes deployment; discuss first |
| Native port | [iOS-port-plan.md](iOS-port-plan.md) | Core (`analyze`, `pick`, `gen`, `build`) is pure and portable |