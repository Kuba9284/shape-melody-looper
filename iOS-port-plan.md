<!-- iOS-port-plan.md -->
# iOS port plan

> **Status (2026-12-02):** a first implementation exists in [`ios/`](ios/README.md) (branch `ios-native-port`). It differs from this plan: the renderer is Core Graphics in a `UIView` driven by `CADisplayLink`, not Metal; YouTube and recent songs are not ported; haptics are CoreHaptics. CI builds an unsigned `.ipa`. Nothing has been validated on a device.

A plan, not an implementation. Nothing here has been validated on a device. Estimates are rough and assume one developer. Items marked **[assumption]** or **[verify]** are things I believe but haven't confirmed.

Companion docs: [README.md](README.md) · [ARCHITECTURE.md](ARCHITECTURE.md) · [AGENTS.md](AGENTS.md)

## Contents

1. [Why port, and what "done" means](#1-why-port-and-what-done-means)
2. [Options considered](#2-options-considered)
3. [Recommendation](#3-recommendation)
4. [Scope and non-goals](#4-scope-and-non-goals)
5. [The sources problem (YouTube and App Store rules)](#5-the-sources-problem-youtube-and-app-store-rules)
6. [Native architecture](#6-native-architecture)
7. [Module-by-module mapping](#7-module-by-module-mapping)
8. [Audio engine and timing](#8-audio-engine-and-timing)
9. [Analysis port (DSP)](#9-analysis-port-dsp)
10. [Generator port and cross-platform parity](#10-generator-port-and-cross-platform-parity)
11. [Rendering plan (Metal)](#11-rendering-plan-metal)
12. [UI and UX (SwiftUI)](#12-ui-and-ux-swiftui)
13. [iOS-only features](#13-ios-only-features)
14. [Data, settings and files](#14-data-settings-and-files)
15. [Performance budgets](#15-performance-budgets)
16. [Accessibility and localization](#16-accessibility-and-localization)
17. [Testing strategy](#17-testing-strategy)
18. [CI/CD and release](#18-cicd-and-release)
19. [Phased roadmap and estimates](#19-phased-roadmap-and-estimates)
20. [Risk register](#20-risk-register)
21. [Web-side prep that makes the port cheaper](#21-web-side-prep-that-makes-the-port-cheaper)
22. [Parity checklist](#22-parity-checklist)
23. [Open questions for the owner](#23-open-questions-for-the-owner)

---

## 1. Why port, and what "done" means

**Why a native app at all?** The web version already runs on iPhone via *Add to Home Screen*. A native app would add things the web can't do well:

- True full screen with no install ritual, App Store distribution, offline-by-default.
- **Reliable audio**: no gesture-unlock dance, background/Bluetooth route handling, sample-accurate clock, and output-latency compensation.
- **Smoother, cheaper rendering** (Metal, 120 Hz ProMotion, real GPU bloom) than Canvas 2D with `shadowBlur`.
- **Haptics** on every hit, share/open-in integration, Files-app access, Photos picker for textures.
- A path to features that need native APIs (widgets, Shortcuts, Live Activities, App Clips).

**Done means:** an iPhone/iPad app that, for any local audio file, produces the *same layout* as the web version (given the same seed/settings), plays it at 60/120 fps with exact beat sync, and offers the same settings, textures and helper cubes, with native menu, haptics, and App Store-compliant sources.

## 2. Options considered

| | A. Harden the PWA | B. Web shell (WKWebView/Capacitor) | C. Native (Swift + Metal) | D. Cross-platform engine (Flutter/Unity) |
|---|---|---|---|---|
| Reuse of current code | 100 % | ~95 % | 0 % code, 100 % design | 0 % code |
| App Store presence | No | Yes | Yes | Yes |
| Audio reliability | Medium (Safari quirks) | Better (native session via plugin) | Best | Good |
| Rendering quality/perf | Canvas 2D | Canvas 2D in WKWebView (≈ Safari) | Metal, best | Good |
| Haptics/Files/Share | Limited | Via plugins | Native | Via plugins |
| Binary/size | n/a | Small | Small | Larger |
| Effort | Days | 1–2 weeks | 10–14 weeks | 8–12 weeks, plus learning |
| Risk | Safari limits | Review risk if "just a website" **[verify]** | Rewrite risk | Dependency weight |
| Maintenance | One codebase | One codebase + shell | Two codebases (must keep parity) | One new codebase |

**On D:** Flutter or Unity could share code with Android later, but the project's core is small and algorithmic (analysis + generator), so a thin native renderer on top of a shared spec is cheaper than adopting an engine. Only worth revisiting if Android becomes a goal.

## 3. Recommendation

A **staged path**, where each stage ships value and de-risks the next:

1. **Stage 0: Harden the PWA** (days). Manifest, service worker, splash images, latency offset, real-device pass. Gives immediate iOS full-screen and offline launch.
2. **Stage 1: Wrapper app (Capacitor)** *(optional, 1–2 weeks)*. If App Store presence matters soon: ship the web build in a WKWebView with native audio-session setup, a native file picker, and haptics via plugin. Keep YouTube **off** in this build (§5).
3. **Stage 2: Native rewrite** (10–14 weeks). SwiftUI shell + Metal renderer + AVAudioEngine + Accelerate DSP, with the generator ported **deterministically** and verified against golden files from the web version.

Skip Stage 1 if the goal is the native experience: it's throwaway effort. Skip Stage 2 if the PWA/wrapper is good enough. **Decision gate after Stage 0:** is the real-device frame rate, audio latency, and install experience acceptable? If yes, stop or wrap; if no, go native.

## 4. Scope and non-goals

**In scope (native v1):** local audio sources, analysis, generation (main cube + helpers), all current settings and textures, menu, recents, haptics, full screen, iPhone + iPad, light/dark irrelevant (the app is dark-only).

**Out of scope for v1:** YouTube downloading, Apple Music streaming access, Android, Mac Catalyst/visionOS, cloud sync, user accounts, social sharing of rendered video (maybe v1.1), in-app purchases.

## 5. The sources problem (YouTube and App Store rules)

This is the single biggest product and compliance risk.

- **YouTube:** the web app uses third-party Piped servers to fetch audio. In an App Store app this likely conflicts with **YouTube's Terms of Service** and with App Store review guidelines on intellectual property and unauthorized content **[verify current wording of Guideline 5.2]**. **Plan: do not ship YouTube audio fetching in the App Store build.** Keep it in the web version, or in a clearly separate sideload/TestFlight-internal flavor behind a build flag.
- **Apple Music / iTunes library:** `MPMediaPickerController` can list library items, but **DRM-protected or streaming items expose no readable asset URL** **[verify per iOS version]**; only locally purchased/imported, non-DRM files work. MusicKit gives playback control but **not raw audio samples**, so it can't feed the analyzer.
- **Viable sources for v1:**
  1. **Files app / iCloud Drive / other providers** via `fileImporter` (UTType.audio): mp3, wav, m4a/aac, aiff, flac (iOS reads FLAC natively **[verify]**).
  2. **Open In / Share Sheet / AirDrop** ("Open in Shape Melody" via document types).
  3. **Local music library (non-DRM only)** via the media picker.
  4. **Built-in demo + a small pack of royalty-free/CC0 tracks** (licenses documented in-app; verify each license).
  5. **Voice Memos / recordings** (they're files).
  6. *(Optional, later)* **Microphone live input**: analyze what's playing nearby (new feature; needs a streaming analyzer).
- **Review notes** should explain: user-supplied files only, no audio is uploaded or stored, no network access except optional features.

## 6. Native architecture

**Language/tooling:** Swift 5.9+ (or current), Xcode current, minimum iOS **17** (SwiftUI Observation, modern MTKView/SwiftUI interop, Swift concurrency maturity) **[assumption: check install-base trade-off for iOS 16]**. No third-party dependencies, mirroring the web ethos.

**Packages** (local Swift packages to keep the core testable and portable):

```
ShapeMelody/
├── App/                   SwiftUI app target, scenes, navigation, settings UI
├── Packages/
│   ├── SMLCore/           PURE Swift, no UIKit/AVFoundation: Onset, Note, Rng, Generator, Layout types, Settings model
│   ├── SMLAudio/          AVFoundation: decode, playback clock, audio session, file import helpers
│   ├── SMLDSP/            Accelerate (vDSP): FFT, spectral flux, peak picking
│   └── SMLRender/         Metal: renderer, shaders, texture generation, particles
└── Tests/                 unit, parity (golden), snapshot, UI
```

**Why `SMLCore` is pure:** it is the part that must match the web version bit-for-bit (layout) and be fast to test on any machine (including Linux CI).

**State management:** an `@Observable` `Session` (current song, notes, layout, playback state) and `@Observable` `Settings` (persisted). The renderer reads an immutable `Layout` snapshot plus the playback clock.

**Concurrency:**

| Work | Where |
|---|---|
| Decode + analysis | background `Task` (priority `.userInitiated`), progress via `AsyncStream` |
| Layout generation | background `Task`; cancellable and **coalesced** when settings change quickly |
| Render loop | `MTKView` delegate on the main run loop (`CADisplayLink`-paced) |
| Audio clock | read-only access from the render thread (lock-free atomic or `AVAudioPlayerNode` query) |

## 7. Module-by-module mapping

| Web (`index.html`) | Native |
|---|---|
| `S`, `DEF`, `localStorage` | `Settings` (`Codable`, `UserDefaults`/`@AppStorage`) with the **same keys and ranges** |
| `analyze`, `fft`, `pick` | `SMLDSP`: `vDSP_DFT`/`vDSP.FFT`, flux, peak picking |
| `gen`, `build`, grids | `SMLCore.Generator` (value types; arrays instead of `Map` grids) |
| Actors, caves, pegs, `ev` | `Layout` struct: `[Rect]`, `[Peg]`, `[Actor]`, `[Event]` |
| `AudioContext`, `AudioBufferSource` | `AVAudioEngine` + `AVAudioPlayerNode` (looping buffer) |
| `getT()` | Sample-time from the player node → seconds (§8) |
| `frame()` | `MTKViewDelegate.draw` + Metal pipeline |
| Textures (`wallTile`, …) | Core Graphics → `MTLTexture` (repeat sampler), generated at launch/on change |
| Custom image | `PhotosPicker` → crop/downscale → stored in app container |
| Settings sheet (`CFG`) | SwiftUI `Form`, generated from a shared `SettingDescriptor` list |
| Home screen | SwiftUI `NavigationStack` |
| HUD | SwiftUI overlay with auto-hide |
| `toast`, `busy` | SwiftUI overlays |
| Wake lock | `UIApplication.shared.isIdleTimerDisabled` |
| Full screen | Native; hide status bar, `prefersHomeIndicatorAutoHidden` |
| YouTube | **Not shipped** (§5) |
| Recents | Security-scoped bookmarks + metadata in SwiftData/UserDefaults |

## 8. Audio engine and timing

**Graph:** `AVAudioPlayerNode → AVAudioMixerNode (volume) → mainMixerNode → output`.

**Loading:** `AVAudioFile` → read into a mono `AVAudioPCMBuffer` (Float32) for analysis, and keep a stereo/original-format buffer (or the file) for playback. Cap at 12 minutes like the web version, or allow longer by streaming `scheduleFile`/segment loops (memory vs simplicity; v1 uses in-memory buffers).

**Looping:** `playerNode.scheduleBuffer(buffer, at: nil, options: .loops)`.

**Clock (sample-accurate):**

```swift
func songTime() -> Double {
  guard let nodeTime = player.lastRenderTime,
        let pt = player.playerTime(forNodeTime: nodeTime) else { return lastT }
  let seconds = Double(pt.sampleTime) / pt.sampleRate
  let t = seconds.truncatingRemainder(dividingBy: duration)
  return t - audioLatencyCompensation   // see below
}
```

**Latency compensation:** `AVAudioSession.outputLatency` (+ `ioBufferDuration`) approximates how far the audible output lags the render time. Add a **user-adjustable offset** (−200…+200 ms) with a calibration screen (tap along to a click). This also fixes Bluetooth, which the web version can't. **[verify]** that reported latency is accurate on AirPods/BT.

**Session:** category `.playback` (plays with the silent switch off), mode `.default`; handle `interruptionNotification` (calls, Siri) → pause and keep the timeline; `routeChangeNotification` (headphones unplugged → pause). Optionally enable the *Audio* background mode and Now Playing controls.

**Pause/resume:** `playerNode.pause()/play()` preserves the timeline. Restart: `stop()` then reschedule from 0.

**Render timing:** each draw reads the clock once and renders at that `t`, same as the web design (position is a pure function of time).

## 9. Analysis port (DSP)

Port `analyze`/`pick` faithfully:

- Hann window 2048, hop 512, mono mixdown, magnitude up to 5 kHz, `ln(1 + 10·m)` compression, half-wave-rectified flux, normalize by the 95th percentile, local max ±3 frames, mean ±10 frames + `0.55 − 0.5·sens`, 50 ms min gap, `−0.02 s` offset, pitch from the strongest 80–2000 Hz bin at frame `i+2`.
- **Implementation:** `vDSP` FFT (real-to-complex), `vDSP_zvmags`/`vDSP_zvabs` for magnitudes, `vvlogf` for log, vectorized flux. Expect it to be far faster than the JS version.
- **Parity issue:** the JS uses `Float32Array` for spectra and flux. vDSP uses Float32 too, but algorithmic differences (FFT scaling, accumulation order) will produce small numeric differences that can flip borderline onsets. **Plan:** (1) match scaling explicitly; (2) define parity as **onset-list agreement within tolerance** (e.g., ≥ 99 % of onsets within ±5 ms) on fixtures, not bit equality; (3) if exact parity of *layouts* is required, **freeze the note list** (export from the web version) for golden tests of the generator, and test DSP separately.
- **Streaming variant (later):** a ring-buffer analyzer for microphone input.

## 10. Generator port and cross-platform parity

The generator is small, deterministic and pure; port it nearly line-for-line, then **prove equality** with golden files.

**Determinism checklist:**

| Concern | JS | Swift |
|---|---|---|
| RNG | `mulberry32` with `Math.imul` and `>>>` | Port with `UInt32` wrapping ops (`&+`, `&*`, `^`, `>>`); same seed derivation |
| Seed | `ALL.length·7919 + round(T·1000)` then `>>>0` | Same, with `UInt32(truncatingIfNeeded:)`; `T` is a Double |
| Floats | IEEE double | `Double` (identical) |
| Rounding | `Math.round` (ties toward +∞) | `(x + 0.5).rounded(.down)` for ties, or avoid ties |
| Comparison epsilon | 0.5 | same |
| Ordering | array order | same order; stable sorts only |
| Grids | `Map` with `i·100003 + j` keys | `Dictionary<Int, [Int]>` with identical keys |
| `Math.random()` use | particles only | non-deterministic RNG for particles only |

**Golden files:** extend the web harness to dump `{settings, notes, layout}` JSON for a corpus of synthetic songs (and a handful of real-song note lists). Swift tests load them, run the generator, and assert **identical** caves, pegs, events and actor paths.

**Types:** `struct Rect { var x0, y0, x1, y1: Double }`, `struct Peg`, `struct Cave`, `struct Actor`, `struct Layout`. Keep `gen` free of classes to avoid ARC overhead in the hot loop.

**Performance:** the DFS is cheap; the main cost in JS is allocation. In Swift, preallocate arrays and reserve capacity. Expect an order of magnitude faster.

## 11. Rendering plan (Metal)

**Why Metal rather than SpriteKit/SwiftUI Canvas/Core Graphics:**

| Option | Pros | Cons |
|---|---|---|
| SwiftUI `Canvas` | Fastest prototype | CPU-bound, poor for thousands of particles + glow |
| SpriteKit | Particles/effects built in | Awkward for infinite tiled textures and exact rect semantics; glow requires effect nodes |
| Core Graphics | Closest to Canvas 2D | CPU raster; the same `shadowBlur` cost problem |
| **Metal** | GPU instancing, additive blending, real bloom, ProMotion | More code (shaders, pipeline) |

**Recommended:** an `MTKView` renderer with these passes, each mirroring a web draw step:

1. **Wall:** fullscreen quad. The fragment shader samples the wall tile with repeat addressing, using UV = `(worldPos × 0.5⁻¹)`-style mapping equivalent to the web's "0.5 world units per tile pixel". Camera uniforms provide world↔screen.
2. **Cave rectangles:** instanced quads (instance buffer: `Rect`), filled black; floor texture sampled inside the same instances (no clip needed).
3. **Edge glow:** instanced rect outlines with a distance-field fragment shader (soft falloff), additive blend. Optionally replace with a bloom pass.
4. **Pegs:** instanced quads + additive halo.
5. **Particles:** a GPU buffer updated by a **compute shader** (position/velocity/age with the same drag and fade), drawn as instanced quads with additive blending. Cap ~4500 as on web, but can go much higher.
6. **Cubes:** instanced outline/solid/glass quads (per-style fragment variants).
7. **Bloom/glow post-process:** render scene to an offscreen texture, threshold, downsample chain + Gaussian blur (`MPSImageGaussianBlur` or hand-rolled), composite additively. Provides the "everything glows" look cheaply and consistently across sizes.
8. **Loop fade overlay** (uniform alpha).

**Visibility culling:** build the visible instance list on the CPU per frame (spatial grid already exists in generation), or upload all rects once and cull in a compute pass.

**Texture generation:** reproduce the six wall tiles and three floors with Core Graphics into 128×128 `MTLTexture`s (`.rgba8Unorm`, mipmapped, repeat sampler). Use the same seeds for stone/stars so looks match the web.

**Resolution:** render at native scale by default; offer a "Battery saver" scale (0.5–0.75×) via the drawable size.

**Frame pacing:** `preferredFramesPerSecond` = 60 or 120 (ProMotion) with `CADisableMinimumFrameDurationOnPhone` set where needed **[verify]**; respect thermal state (§15).

## 12. UI and UX (SwiftUI)

**Navigation:** `NavigationStack` with Home → Player (full-screen cover). Settings as a sheet with detents (`.medium`, `.large`).

**Home:** search field becomes **"Open file…"** (since there's no YouTube): big **Choose a song** button (Files), **Play demo**, **Built-in tracks**, **Recent** list (title, duration, small waveform thumbnail rendered from the analysis), and a settings button. Drag-and-drop (iPad) and Open-In supported.

**Player:** edge-to-edge Metal view; tap toggles an auto-hiding glass control bar (back, play/pause, restart, settings). Gestures: two-finger tap = pause; swipe down = back (optional, off by default to avoid accidents).

**Settings:** sections mirror the web `CFG` (Gameplay, Look, Textures, Display, Audio). Sliders with live values, segmented controls for options, a Photos picker for the custom wall image, a **Calibrate audio sync** screen, Reset. Changes marked "↻" show a small inline progress indicator while the layout regenerates in the background.

**Loading state:** a determinate progress view (decode → analyze → generate) using the `AsyncStream` progress.

**Haptics:** (§13). **Sound design:** none; the song is the sound.

**Design language:** dark-only, the existing palette (`#ffe53b` accent, glass panels), SF Pro, 44 pt tap targets, safe-area aware, Dynamic Island aware.

## 13. iOS-only features

| Feature | Notes |
|---|---|
| **Haptics** | `CHHapticEngine` transient taps on each main-cube hit (intensity from onset strength, sharpness from pitch). Rate-limit for fast songs; optional setting; respects Low Power Mode |
| **Open In / Share Sheet** | Document types for audio; handle `onOpenURL` with security-scoped access |
| **Files integration** | `fileImporter`; persist **bookmarks** so Recents reopen without re-picking |
| **Photos picker** | `PhotosPicker` for the custom wall image (no permission prompt) |
| **Shortcuts / Siri** | App Intent: "Play [file] in Shape Melody" |
| **Live Activity / widget** | Out of scope for v1 |
| **Screen recording** | Use ReplayKit or just rely on system screen recording; a **"Record video"** feature (render to `AVAssetWriter` offline, faster than real time, with the original audio) is a strong v1.1 candidate |
| **Idle timer / home indicator** | disabled/auto-hidden while playing |
| **iPad** | Split-view-friendly layout, pointer and keyboard shortcuts (space, esc) |
| **Orientation** | All; the renderer reads size each frame |

## 14. Data, settings and files

- **Settings:** same keys/ranges as web (`speed`, `size`, `helpers`, `gap`, `turn`, `sens`, `zoom`, `glow`, `parts`, `wall`, `pegs`, `cube`, `wallTex`, `floorTex`, `frame` (moot), `res` → render scale, `vol`). Stored with `@AppStorage`/`UserDefaults`. Provide **import/export** of settings JSON so a user can move from web to app.
- **Custom image:** stored as a 256×256 JPEG in Application Support; referenced by the settings.
- **Recents:** model `{bookmarkData, title, duration, lastPlayed, cachedNotes?}`. Cache the **onset list** (not audio) keyed by a content hash so reopening a file skips analysis.
- **Cache location:** `Caches/` for derived data (note lists), `Application Support/` for user data.
- **No network by default.** If any optional network feature is added later, declare it in the privacy manifest.

## 15. Performance budgets

| Metric | Target |
|---|---|
| Frame time | ≤ 8.3 ms at 120 Hz on ProMotion; ≤ 16.6 ms at 60 Hz on older devices |
| Analysis (4-min song) | ≤ 1 s on A15+ (vDSP) |
| Layout generation (900 notes) | ≤ 100 ms |
| Memory | < 300 MB for a 12-minute song (decoded mono + stereo copies) |
| Cold start | < 1 s to home |
| Energy | Sustained play at 60 Hz on iPhone SE-class hardware without thermal throttling for 10 minutes |

**Thermal/battery:** observe `ProcessInfo.thermalState` and `isLowPowerModeEnabled`; automatically drop to 60 Hz, reduce particle cap, and lower bloom resolution. Add a visible "Battery saver" setting.

**Profiling plan:** Instruments (Metal System Trace, Time Profiler, Allocations, Energy Log) on a device matrix.

## 16. Accessibility and localization

- **VoiceOver:** all controls labeled; Home list rows announce title and duration; the player view has an accessibility description ("Animation playing: song title").
- **Reduce Motion:** disable particle bursts and shorten flashes; offer a calm preset (no glow pulses).
- **Photosensitivity:** flashes occur at note rate; add a **flash-intensity** setting and a warning on first launch **[important for fast songs]**.
- **Dynamic Type:** menu and settings scale; the player HUD uses fixed-size icons.
- **Color vision:** add palettes (deuteranopia/protanopia-safe) for peg colors.
- **Localization:** String Catalogs; English at launch, structure ready for more. Avoid baking text into images.

## 17. Testing strategy

| Layer | Tests |
|---|---|
| `SMLCore` | Unit tests for RNG, geometry, generator invariants (same three the web harness checks: no peg in cave, no overlap, exact speed) |
| **Parity** | Golden JSON from the web harness for a corpus of songs; Swift must reproduce layouts exactly; note-list tolerance tests for DSP |
| DSP | Synthetic signals (clicks, sine plucks), known onsets; compare against the JS detector on fixture audio |
| Audio | Device tests: loop seam, pause/resume, interruptions, route changes, latency calibration |
| Rendering | Snapshot tests of fixed frames (CPU reference vs Metal within tolerance); visual review of every texture/floor/cube style |
| UI | XCUITest flows: import → play → settings → back; accessibility audits |
| Performance | `XCTMetric` (CPU, memory, clock) for build and a scripted playback |
| Soak | 30-minute loop on device; memory flat; no drift between audio and visuals |
| Device matrix | iPhone SE/mini, a current Pro (ProMotion), an iPad; current and previous iOS |

**Fixtures:** a few short **self-generated** audio files (synthesized in code, no licensing issues) plus note-list JSON from the web harness.

## 18. CI/CD and release

- **CI (GitHub Actions, macOS runners):** build, run `SMLCore`/DSP tests on every PR; run parity tests against golden files stored in the repo; lint/format (SwiftFormat/SwiftLint optional).
- **Fastlane** for signing, TestFlight uploads and screenshots.
- **TestFlight:** internal builds per merge to `main`; external beta before release.
- **App Store assets:** icon (extend the current glyph), 6.7″ / 6.1″ / iPad screenshots (record from the app), preview video, description, keywords, support URL.
- **Privacy:** no data collected → "Data Not Collected" nutrition label; privacy manifest if any required-reason APIs are used (e.g., `UserDefaults`, file timestamps **[verify requirements]**).
- **Age rating / review notes:** flashing-light warning; user-supplied audio only; no streaming or downloading.
- **Versioning:** SemVer; keep a changelog; tag releases.

## 19. Phased roadmap and estimates

Rough, one developer, part-time-ish weeks of focused effort; adjust to your pace.

| Phase | Deliverable | Estimate | Exit criteria |
|---|---|---|---|
| **0. PWA hardening** | Manifest, service worker, splash images, latency offset, real-device pass on web | 3–5 days | Installs full screen; offline cold start; frame rate acceptable on target iPhone |
| **Decision gate** | Native vs wrapper vs stay web | 1 day | Written decision |
| **1. Wrapper (optional)** | Capacitor shell: audio session, file picker, haptics plugin; YouTube disabled | 1–2 weeks | TestFlight build passes smoke tests |
| **2a. Core + DSP** | `SMLCore` generator + RNG; `SMLDSP`; golden parity tests green | 2–3 weeks | Layout parity on the full corpus; onset parity within tolerance |
| **2b. Audio** | Engine, clock, loop, pause, interruptions, latency calibration | 1–2 weeks | 30-min soak, no drift; calibration works with BT |
| **2c. Renderer** | Metal passes 1–6, textures, particles, cubes, helpers | 3–4 weeks | Visual parity review; ≥ 60 fps on oldest target |
| **2d. Bloom + polish** | Post-process glow, ProMotion, thermal handling | 1 week | Smooth at 120 Hz on a Pro device |
| **2e. UI** | SwiftUI home/player/settings, recents, import flows, Photos picker | 2 weeks | All settings reachable; VoiceOver pass |
| **2f. iOS features** | Haptics, Open-In, Shortcuts, iPad layout | 1–2 weeks | Feature checklist done |
| **3. Hardening & release** | Test matrix, accessibility, App Store assets, review | 2 weeks | Approved build |

**Total native path:** about 12–17 weeks including buffers; Stage 0 + 1 alone: about 2–3 weeks.

**Milestone demos:** (M1) CLI/test target prints a layout JSON identical to web; (M2) audio + moving square with no art; (M3) full look; (M4) TestFlight.

## 20. Risk register

| # | Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|---|
| 1 | YouTube feature blocks App Store approval | High if included | High | Exclude it from the store build (§5) |
| 2 | DSP differences change onsets vs web | Medium | Medium | Tolerance-based parity; freeze note lists for generator tests |
| 3 | Generator parity bugs (RNG, rounding) | Medium | High | Golden files; port RNG first; test on every PR |
| 4 | Audio latency/drift on Bluetooth | Medium | Medium | Output-latency compensation + calibration screen |
| 5 | Metal learning curve and glow performance | Medium | Medium | Prototype with `Canvas` first; bloom resolution scaling |
| 6 | Photosensitive users harmed by flashing | Low–Med | High | Flash-intensity setting, first-run warning, Reduce Motion support |
| 7 | Two codebases drift apart | High over time | Medium | Shared golden corpus; version the "layout spec"; CI parity checks |
| 8 | Large files / long songs memory | Low | Medium | Cap length; stream `scheduleFile` later |
| 9 | App Store review rejects a wrapper as "web clip" | Medium (Stage 1) | Medium | Add real native value (haptics, Files, Open-In); or skip Stage 1 |
| 10 | Licensing of bundled sample tracks | Low | Medium | Prefer self-synthesized or clearly CC0 tracks; record licenses |
| 11 | Scope creep (video export, Android) | High | Medium | Defer to v1.1+; keep a parked list |

## 21. Web-side prep that makes the port cheaper

Do these on the web project now; each also improves it:

1. **Freeze a "layout spec."** Document `gen`/`build` exactly (done in ARCHITECTURE.md) and version it. Any behavioral change bumps the spec version.
2. **Add the Node harness to the repo** (`tests/`) and make it emit **golden JSON** (`settings`, `notes`, `layout`) for a fixed corpus. These become the Swift parity fixtures.
3. **Seed override:** support a URL/query seed so layouts are reproducible across platforms.
4. **Separate pure from DOM code** inside the single file (already roughly sectioned): `analyze`, `pick`, `gen`, `build` shouldn't touch the DOM. (Already true for `gen`/`pick`; `build` reads `S` and writes globals, so wrap it into a function of `(notes, T, settings)`.)
5. **Latency offset setting** on web, to learn the right UX for native calibration.
6. **Export/import settings JSON** on web for cross-platform continuity.
7. **Measure real-device performance** on web first (frame time with glow on/off) to set native budgets.
8. **Collect a corpus of real note lists** (from your own audio) to catch detector edge cases early.

## 22. Parity checklist

Status key: ⬜ not started · ✅ done (fill in as the port proceeds).

**Core behavior**

- ⬜ Onset detection (FFT 2048/512, flux, thresholds)
- ⬜ Pitch class → hue
- ⬜ Generator: DFS, backtracking, grids, invariants
- ⬜ Min-spacing retry ladder (×1, 1.4, 2, 3, 4.5)
- ⬜ Closing hit at `T − 0.02`
- ⬜ Helpers: assignment, burst caps, spawn search, shorter-burst fallback
- ⬜ Deterministic seeding (matches web)

**Playback**

- ⬜ Looping, pause/resume, restart
- ⬜ Sample-accurate clock + latency offset
- ⬜ Interruptions and route changes
- ⬜ 12-minute cap (or streaming)

**Look**

- ⬜ Wall colors (5), edge glow, cave fill
- ⬜ Wall textures (plain, bricks, tiles, dots, stripes, stone, custom image)
- ⬜ Cave floors (black, grid, dots, stars)
- ⬜ Pegs (rainbow / by pitch / yellow), flash on hit
- ⬜ Particles (cap, drag, fade, helper scaling)
- ⬜ Cubes (outline/solid/glass), helper styling
- ⬜ Bloom/glow levels (Off/On/Max)
- ⬜ Zoom, loop fade

**UI**

- ⬜ Home: open file, demo, recents
- ⬜ Player HUD with auto-hide
- ⬜ Settings (all keys), reset, custom image
- ⬜ Loading progress, error messages (same wording)
- ⬜ iPad layout, keyboard shortcuts

**Native extras**

- ⬜ Haptics
- ⬜ Open In / Share
- ⬜ Files bookmarks
- ⬜ Calibration screen
- ⬜ Reduce Motion / flash-intensity
- ⬜ Accessibility audit

**Not carried over by design:** YouTube search/download; "Screen shape: 1:1" (moot natively, can be kept as an option).

## 23. Open questions for the owner

1. **Goal:** is this a personal tool, a portfolio piece, or a public App Store product? (Changes how much compliance, polish and accessibility work is warranted.)
2. **YouTube:** are you willing to ship without it in the store build? If not, the plan needs a legal review first.
3. **Minimum iOS version** (iOS 17 simplifies SwiftUI and Metal interop; iOS 16 widens reach).
4. **Android** in the future? If yes, shared-core options (Kotlin Multiplatform or C++ core) deserve a look before writing the Swift core.
5. **Video export** (render the animation to a shareable video with the original audio): in v1 or v1.1? It's likely the most-shared feature.
6. **Monetization:** free, paid up front, or none? (Affects privacy manifest, review notes, and whether any SDK is needed. The plan assumes none.)
7. **Licensing** for the repository and any bundled tracks.
8. **Photosensitivity policy:** acceptable default flash intensity and whether to require the warning interstitial.
9. **Branding:** the name "Shape Melody" and icon: any trademark checks before submission.