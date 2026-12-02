# Shape Melody Looper: native iOS port

A SwiftUI app that reproduces the web app (`../index.html`) 1:1: same onset detector, same deterministic layout generator, same Canvas-style renderer and settings. It adds **haptics on every bounce**.

Status: **builds in CI and produces an unsigned `.ipa`. It has not been run on a device.** See "Verified vs not verified" below.

## Getting the unsigned .ipa

CI (`.github/workflows/ios.yml`) builds `ShapeMelody-unsigned.ipa` on every push to `ios-native-port` and uploads it as the `ShapeMelody-unsigned-ipa` artifact. Releases are not currently published; download the artifact from the latest successful run on the `ios-native-port` branch.

The bundle has no code signature and no provisioning profile (checked: no `_CodeSignature`, no `embedded.mobileprovision`). Bundle id `com.kuba9284.shapemelody`, iOS 17.0+, arm64, background mode `audio`. To install it you must sign it yourself:

| Tool | Notes |
|---|---|
| Sideloadly / AltStore | Sign with a free Apple ID; the app expires after 7 days and must be re-signed. |
| TrollStore | Installs without re-signing on supported iOS versions. |
| Your own certificate | `codesign`/Xcode with a development or distribution profile. |

## Layout

```
ios/
  Package.swift        SMLCore: Foundation-only core, testable on macOS CI
  Sources/SMLCore/     Mulberry, V8Sort, Types, Settings, Generator, Detector, Demo
  Tests/SMLCoreTests/  ParityTests: Swift vs golden files from the REAL web script
  App/                 SwiftUI app: renderer, textures, audio engine, haptics, views
  Scripts/             Vector app-icon generator (writes AppIcon.appiconset/icon-1024.png)
  project.yml          XcodeGen spec (Xcode project is generated, not committed)
tests/
  golden.js            runs the web script in Node, writes tests/golden/*.json
  v8sort-check.js      reference V8 sort used to verify the Swift port
  golden/              13 layout cases + RNG, sort and detector fixtures
```

## How parity is checked

The web script is the specification. `tests/golden.js` runs it with a stubbed DOM and records its output; `swift test` rebuilds the same cases in Swift and compares.

- **RNG:** `mulberry32` compared as exact 32-bit integers.
- **V8 sort:** the helper direction shuffle uses `.sort(() => rnd() - .5)`, whose result depends on V8's TimSort comparator call order. `V8Sort.swift` replicates it (checked on 20000 random arrays).
- **Layout:** caves, pegs, actors, path points and events must equal the web output for 13 scenarios (sparse, fast with helpers, long, turn extremes, peg pitch modes, cube sizes, gaps, dense trills). A guard test fails if the golden data is trivially small.
- **Invariants:** AGENTS.md section 5 is asserted on every case.
- **Detector:** compared to the web detector with a tolerance (float rounding differs between JS doubles and Swift Float).
- **Settings:** old and new saves merge over defaults.

## Native-only additions and deliberate differences

| Area | Web | iOS |
|---|---|---|
| Haptics | none | CoreHaptics transient per bounce: intensity from onset strength, sharpness from pitch; helpers lighter; main cube adds a soft rumble; falls back to `UIImpactFeedbackGenerator`. Settings: Haptics level. |
| Audio clock | `AudioContext.currentTime` | player render time minus output latency, plus a "Sync offset" setting (Bluetooth lag). |
| Rebuild while playing | `rebuild()` resets state, so every past bounce fires at once and the camera restarts from the origin | Past events are skipped silently and the camera stays put. Firing them would cause a haptic storm. |
| Interruptions | tab visibility | pauses on audio interruption; restarts cleanly when the route changes. |
| File input | `<input type=file>` | `fileImporter` (mp3, wav, m4a, ...); custom wall image via `PhotosPicker`. |
| Not ported | YouTube search and playback, recent songs list | |

## Verified vs not verified

**Verified (ran in CI on macOS):** the Swift core compiles and passes the 9 parity tests; the app target compiles for iOS 18.5 SDK; the IPA is produced and contains no signature.

**Not verified (never run on a device or simulator):** haptic feel, 60 fps with Core Graphics drawing, audio/visual sync and the latency compensation, glow and shadow-blur look (CoreGraphics and Canvas blur differ), texture appearance, the settings sheet layout, file import, interruption handling. The demo song is synthesised natively and is not guaranteed to produce the same layout as the web demo. The renderer was compared with the web `frame()` by reading, not by pixel comparison.

## Running the checks yourself

```
node tests/v8sort-check.js && node tests/golden.js && git diff --exit-code tests/golden
cd ios && swift test                      # macOS with Xcode
cd ios && swift Scripts/generate-app-icon.swift && xcodegen generate && open ShapeMelody.xcodeproj
```
