# shape-melody-looper<!-- README.md -->
# Shape Melody Looper

Turn any song into a bouncing-cube light show. Drop in an audio file (or search YouTube), and a glowing cube flies through a solid wall, **hitting a small colored peg on every note**. Cave edges glow, pixel clouds burst, and when the song ends it loops.

- **One file.** The whole app is `index.html` (about 45 KB). No build step, no dependencies, no server.
- **Runs on your device.** Audio analysis happens in the browser. Nothing you load is uploaded anywhere.
- **Made for phones.** Full-screen on iOS (via Add to Home Screen), safe-area aware, touch-friendly.

> **Status:** working prototype. It has been exercised with a scripted stand-in browser (layout, rendering code paths, every texture/color combination) but **not yet on real devices with real audio**. See [Known limitations](#known-limitations).

Related docs: [ARCHITECTURE.md](ARCHITECTURE.md) · [AGENTS.md](AGENTS.md) · [iOS-port-plan.md](iOS-port-plan.md)

---

## Table of contents

1. [What it does](#what-it-does)
2. [Try it](#try-it)
3. [Using the app](#using-the-app)
4. [iPhone and iPad: full screen](#iphone-and-ipad-full-screen)
5. [Settings reference](#settings-reference)
6. [Textures](#textures)
7. [Helper mini-cubes](#helper-mini-cubes)
8. [YouTube: read this first](#youtube-read-this-first)
9. [How it works (short version)](#how-it-works-short-version)
10. [Privacy and stored data](#privacy-and-stored-data)
11. [Browser support](#browser-support)
12. [Performance tips](#performance-tips)
13. [Troubleshooting and FAQ](#troubleshooting-and-faq)
14. [Known limitations](#known-limitations)
15. [Project layout](#project-layout)
16. [Development](#development)
17. [Roadmap](#roadmap)
18. [Credits and inspiration](#credits-and-inspiration)
19. [Legal](#legal)
20. [License](#license)

---

## What it does

1. You give it a song (upload, YouTube, or the built-in demo).
2. It listens for **note onsets** (spectral flux with adaptive thresholding) and the **pitch** of each one.
3. It generates a **map just for that song**: a cube moving in 45° diagonals at one constant speed, flipping one axis on every note, with a peg marking each bounce. The map is found by simulating the path and backing up whenever it would run into its own pegs.
4. The map is drawn as a **solid wall with a cave carved out around the path**. The audio is the clock: each bounce lands exactly on its note.
5. When the audio loops, so does the animation.

The look and the bounce-generation idea are inspired by the "bouncing square" videos and quasar098's open-source recreation of them (see [Credits](#credits-and-inspiration)).

## Features

| Area | What you get |
|---|---|
| **Sources** | Upload `.mp3` / `.wav` (anything your browser can decode), YouTube search/paste via community Piped servers, a built-in synthesized **demo melody**, a **Recent** list for YouTube songs |
| **Animation** | Constant-speed cube, exact beat sync, per-song generated cave, colored pegs, pixel-burst particles, glowing edges, seamless loop with a closing hit at the loop point |
| **Fast songs** | Up to 4 **helper mini-cubes** (1/3 size) take the notes the main cube is too slow for |
| **Look** | 5 wall colors, 7 wall textures (including **your own image**), 4 cave floors, 3 cube styles, glow and particle levels, zoom |
| **Menu** | Home screen with search, upload, demo and recents; auto-hiding in-play controls; settings sheet |
| **iOS** | Full-screen web-app mode, safe-area padding, home-screen icon, wake lock, blocked pull-to-refresh and pinch-zoom |
| **Settings** | About 20 options, saved on the device, with Reset |

## Try it

### Option 1: open the file

Download `index.html` and open it in a browser. Tap **Play demo** to see it work without any audio file.

### Option 2: GitHub Pages (recommended for phones)

1. Push `index.html` (and the docs) to a GitHub repository.
2. **Settings → Pages → Build and deployment → Deploy from a branch → `main` / `/ (root)`**.
3. Open `https://<your-username>.github.io/<repo-name>/`.

Serving over HTTPS also enables the Wake Lock API (keeps the screen on while playing).

### Option 3: any static host

It is a single static file. Netlify, Cloudflare Pages, S3, or `python3 -m http.server` all work.

## Using the app

### Home screen

- **Search box.** Type a song name, or paste a YouTube link (`youtube.com/watch?v=…`, `youtu.be/…`, `/shorts/…`). Tap a result to load it. See [YouTube](#youtube-read-this-first).
- **Upload .mp3 / .wav.** Pick a file from your device. You can also drag a file onto the page on desktop.
- **Play demo.** Generates a short synthesized melody in the browser, with a fast bar, so you can see helpers and the loop without any file.
- **Recent.** YouTube songs you have played before.
- **Settings (⚙).** See [Settings reference](#settings-reference).

### While playing

The control bar fades out after a few seconds. **Tap the screen** to bring it back (tap again to hide).

| Button | Action |
|---|---|
| ‹ | Back to the menu (stops audio) |
| ❚❚ / ▶ | Pause / resume |
| ↺ | Restart the song and animation |
| ⛶ | Full screen (desktop/iPad; on iPhone it shows how to install) |
| ⚙ | Settings (the song keeps playing; changes apply live) |

### Keyboard (desktop)

| Key | Action |
|---|---|
| `Space` | Pause / resume |
| `Esc` | Close settings, or go back to the menu |
| `F` | Toggle full screen |

## iPhone and iPad: full screen

Safari on iPhone does not allow a web page to enter full screen. The supported route is to install the page as a web app:

1. Open the page in **Safari**.
2. Tap **Share → Add to Home Screen → Add**.
3. Launch **Shape Melody** from your home screen.

In that mode there is no browser bar, the canvas extends under the status bar and home indicator (safe areas are respected for the controls), pull-to-refresh and pinch-zoom are disabled, and the full-screen buttons hide themselves. On iPad and desktop the **⛶** button uses the Fullscreen API instead.

Other iOS notes:

- **Start playback with a tap.** iOS only allows audio after a user gesture; the app does this for you when you tap a song or button.
- **Silent switch.** Web Audio can be muted by the ring/silent switch on some iOS versions. The app asks for the "playback" audio session where supported, but if you hear nothing, check the switch and volume first.
- **Screen sleep.** While playing, the app requests a wake lock (needs HTTPS and a recent iOS).

## Settings reference

Open **⚙** from the menu or the play bar. Values are saved on this device. **↻** means the layout is regenerated when you change it (quickly, usually under a second). Everything else applies instantly. **Reset** restores defaults.

### Gameplay

| Setting | Range / options | Default | Effect |
|---|---|---|---|
| Cube speed ↻ | 120–420 | 250 | Per-axis speed in world units/second (diagonal speed ≈ 1.41×). Faster means longer hops between notes and a bigger map |
| Cube size ↻ | 14–40 | 22 | Full cube width in world units. Larger cubes need more room, so dense songs may drop more notes |
| Helper mini-cubes ↻ | Off, 1–4 | 2 | Max simultaneous helpers for fast passages |
| Minimum note spacing ↻ | 60–300 ms | 100 ms | Notes closer than this can't be played by the main cube (helpers take them if enabled). Lower is more notes but a tighter map |
| Direction changes ↻ | 0–60 % | 18 % | Chance of trying the other bounce axis first. Higher makes the cave wind more |
| Note sensitivity ↻ | 0–100 % | 50 % | How readily the detector reports onsets. Raise for quiet or smooth audio; lower for busy audio |

### Look

| Setting | Options | Default |
|---|---|---|
| Zoom | 60–200 % | 100 % |
| Wall color | Blue, Purple, Green, Red, Dark | Blue |
| Peg colors | Rainbow (golden-angle steps), By pitch (note pitch class), Yellow | Rainbow |
| Cube style | Outline, Solid, Glass | Outline |

### Textures

| Setting | Options | Default |
|---|---|---|
| Wall texture | Plain, Bricks, Tiles, Dots, Stripes, Stone, My image | Plain |
| Your own wall image | Choose image… / Remove | none |
| Cave floor | Black, Grid, Dots, Stars | Black |

### Display

| Setting | Options | Default |
|---|---|---|
| Glow | Off, On, Max | On |
| Particles | Off, Low, Normal, Lots | Normal |
| Screen shape | Full screen, Square 1:1 | Full screen |
| Sharpness | Battery saver (1×), Normal (1.5×), Crisp (2×) | Crisp |

### Audio and YouTube

| Setting | Options | Default |
|---|---|---|
| Volume | 0–100 % | 100 % |
| Your own Piped server | URL (optional) | empty |

## Textures

Textures are generated in the browser from tiny procedural tiles, so there are no image assets to ship.

- **Wall textures** tint to the current wall color. They live in *world space*: they scroll and zoom with the cave.
- **Cave floors** are drawn only inside the carved cave.
- **My image** takes any photo from your device. It is center-cropped to a square, downscaled to 256×256, tiled as a **mirrored 2×2** (so seams disappear), tinted lightly with the wall color, and stored in `localStorage` (about 20 KB). **Remove** deletes it.

## Helper mini-cubes

Notes arrive faster than the main cube can physically hit pegs (it needs room for each bounce). With helpers on:

1. The main cube takes notes in order, skipping any note closer than the minimum spacing to the previous one.
2. Skipped notes are dealt to **helpers**: small cubes at **1/3 size** with their own pegs, drawn in cyan.
3. A helper **pops in nearby**, digs its own little tunnel, bounces on its notes, and fades out about 0.3 s after its last one. A helper keeps going while the fast section lasts (up to 120 notes).
4. Their pegs and tunnels obey the same rules as the main cube's: no peg ever sits inside any cave.

In my scripted tests on a dense synthetic song, the main cube alone could play about 113 of 200 notes, and with helpers on, 197–200 of 200.

## YouTube: read this first

A web page cannot read audio out of YouTube directly (browsers block it, and YouTube does not offer a download API). This app goes through **community Piped servers**, which are third-party services:

- Search: `GET <server>/search?q=…&filter=videos`
- Audio: `GET <server>/streams/<videoId>` → picks an audio stream (prefers AAC/M4A near 128 kbps) → downloads it → decodes it in your browser.
- The list of servers comes from the Piped project's public instance list, with a built-in fallback list. Several are tried in parallel/sequence.
- You can add **your own server** in Settings.

**Expect it to be flaky.** Public servers come and go, get rate-limited, or get blocked by YouTube. If YouTube fails, upload a file instead.

**Rules and responsibility.** Downloading audio from YouTube may violate YouTube's Terms of Service and may infringe copyright depending on where you live and what you load. Only use music you have the right to use. The author does not host or distribute any audio. Videos longer than 12 minutes are refused (memory and time).

**Not yet verified:** the YouTube path was written against Piped's documented behavior but could not be tested from the build environment (no internet). If something in it breaks on your device, that is a bug worth reporting.

## How it works (short version)

```
audio ──► decode ──► onset detection ──► note list (time, pitch)
                                              │
                    min-spacing split ◄───────┘
                    │              │
              main notes      leftover notes
                    │              │
        DFS path + backtracking    └─► helper bursts (same generator, small cubes)
                    │
          caves[] + pegs[] + events[]
                    │
 requestAnimationFrame loop: audio clock → positions → draw
```

- **Onsets:** 2048-point FFT, hop 512, log-compressed spectral flux, local-maximum + adaptive threshold, 50 ms minimum gap.
- **Pitch:** strongest FFT bin in 80–2000 Hz just after each onset, mapped to a pitch class for colors.
- **Layout:** depth-first search over "flip x or flip y" at each note; a branch is rejected if its flight would hit an existing peg or its new peg would lie in an existing cave; dead ends back up.
- **Clock:** `AudioContext.currentTime` modulo song length. Pause = `AudioContext.suspend()`.

Full detail: [ARCHITECTURE.md](ARCHITECTURE.md).

## Privacy and stored data

- **Audio you upload never leaves your device.**
- **Network requests the app can make** (only when you use YouTube):
  - the Piped instance list (`piped-instances.kavin.rocks`),
  - Piped API servers for search and audio,
  - `i.ytimg.com` for result thumbnails.
- No analytics, no cookies, no accounts.
- **`localStorage` keys** (all on your device):

| Key | Contents |
|---|---|
| `sml.s` | Settings JSON |
| `sml.img` | Your custom wall image (256×256 JPEG data URL) |
| `sml.rec` | Up to 8 recent YouTube songs (id, title, channel, duration) |

Clear site data in your browser to remove everything.

## Browser support

Written for current Safari (iOS/iPadOS 15+), Chrome, Edge and Firefox. Features that need newer engines degrade gracefully where possible:

| Feature | Needs | If missing |
|---|---|---|
| `Promise.any` (YouTube server race) | iOS 15 / modern browsers | YouTube search fails |
| `dvh` units (settings sheet height) | iOS 15.4+ | falls back to `vh` |
| `CanvasPattern.setTransform`, `DOMMatrix` (textures) | modern browsers | textures are skipped, plain color used |
| Screen Wake Lock | HTTPS + recent iOS/Chrome | screen may sleep |
| `navigator.audioSession` | newer iOS | audio may follow the silent switch |
| Fullscreen API | desktop/iPad | iPhone shows install hint instead |

**Actually tested so far:** a scripted stand-in browser only. Real-device testing is on the [Roadmap](#roadmap).

## Performance tips

If it stutters (older phones, very dense songs):

1. Settings → **Sharpness → Battery saver**.
2. **Glow → Off** (the biggest saver; glow uses additive blending and blur).
3. **Particles → Low** or Off.
4. Raise **Minimum note spacing**, or lower **Note sensitivity**, to reduce hits.
5. Use **Square 1:1** to draw fewer pixels.

## Troubleshooting and FAQ

**Nothing plays / no sound on iPhone.** Tap a song or button (iOS needs a gesture). Check the ring/silent switch and volume. Try installing via Add to Home Screen.

**"Couldn't find enough notes in that audio."** The detector found fewer than 2 onsets. Raise **Note sensitivity**; ambient or very smooth audio has few attacks.

**"Couldn't fit a layout."** The generator couldn't place every bounce even after relaxing spacing. Raise **Minimum note spacing**, reduce **Cube size** or **Cube speed**, or turn helpers on.

**It seems to skip notes in fast parts.** The main cube drops notes closer than the minimum spacing. Turn on **Helper mini-cubes** (Settings → Gameplay) or lower the spacing.

**Changing a setting made the map jump.** Settings marked ↻ regenerate the layout while the song keeps playing; the cube restarts from the new map at the current time.

**YouTube says it couldn't reach a server.** Try again, try another result, add your own Piped server in Settings, or upload a file.

**My custom wall image doesn't show.** Set **Wall texture → My image**. If you chose an image before choosing the option, the app switches for you; if browser storage is blocked (private mode) the image only lasts for the session.

**The page isn't full screen on iPhone.** Use Add to Home Screen (see above). Safari doesn't allow full screen from a page on iPhone.

**It looks blurry.** Set **Sharpness → Crisp** (costs battery).

**Can I use it offline?** The file works offline once loaded in a tab, but there is no service worker yet, so it won't launch offline from a cold start. Uploads and the demo don't need a network.

## Known limitations

- Untested on real devices and with real audio (see [Browser support](#browser-support)).
- Onset detection is a general-purpose heuristic. It works best on clear melodic or percussive audio; dense mixes may need the sensitivity slider.
- No latency compensation: on Bluetooth headphones the picture can lead the sound.
- Notes closer than the minimum spacing are dropped unless helpers can take them. In a 900-note stress test, roughly 95–99 % of notes were played with helpers on.
- Analysis runs on the main thread; a long track can freeze the UI for a couple of seconds while it processes.
- Songs longer than 12 minutes are refused.
- Seeking and scrubbing are not supported (the animation is pre-generated against a fixed clock).
- YouTube support depends on third-party servers (see above).

## Project layout

```
.
├── index.html            # the entire app (HTML + CSS + JS)
├── README.md             # you are here
├── ARCHITECTURE.md       # how the code works and why
├── AGENTS.md             # rules and recipes for AI coding agents
├── iOS-port-plan.md      # plan for a native iOS version
├── ios/                  # native SwiftUI port (see ios/README.md)
└── tests/                # Node golden-file generator for the Swift parity tests
```

Inside `index.html`, sections are separated by banner comments (`/* ---------- … ---------- */`): settings → state → textures → audio analysis → world generation → playback → demo → YouTube → recents → settings sheet → full screen/layout → wiring → render.

## Native iOS app (work in progress)

A native SwiftUI port with haptics lives in [`ios/`](ios/README.md). CI builds an **unsigned `.ipa`** (rolling pre-release `ios-latest`, branch `ios-native-port`) that you sign yourself with Sideloadly, AltStore, TrollStore or your own certificate. It compiles and passes the layout/detector parity tests in CI, but it has **not been run on a device**.

## Development

There is no build. Edit `index.html`, reload.

- **Editing rules** (single file, no dependencies, UI string style, invariants): see [AGENTS.md](AGENTS.md).
- **Verifying changes without a browser:** AGENTS.md includes a small Node harness that stubs the DOM, runs the real script, builds layouts for synthetic songs, and asserts the key invariants (no peg inside a cave, no cube overlapping a peg, exact speed). Run it before and after every change to the generator.
- **Serving locally:** `python3 -m http.server 8000` and open `http://localhost:8000/`.

## Roadmap

Near term:

- [ ] Real-device pass on iPhone and iPad Safari (audio unlock, full screen, safe areas, performance).
- [ ] Check every texture and floor visually; tune contrast.
- [ ] Add the Node harness to the repo as `tests/`.
- [ ] Service worker + web manifest for offline launch and a richer install experience.
- [ ] Audio/visual **latency offset** setting.

Later:

- [ ] Move analysis to a Web Worker.
- [ ] Share/export a layout (seed + settings) as a link.
- [ ] More cube/peg skins; color-blind-friendly palettes.
- [ ] MIDI file input (exact notes instead of detection).
- [ ] Native iOS app: see [iOS-port-plan.md](iOS-port-plan.md).

## Credits and inspiration

- The "bouncing square" video format, and **[quasar098/midi-playground](https://github.com/quasar098/midi-playground)** ("square bounce"), an open-source recreation. This project reimplements the *idea* (diagonal bounces on note times, path generated by simulation with backtracking, pegs at bounce points, safe-area cave) from scratch in JavaScript. No code was copied. If you want to reuse anything from that repository directly, check its license first.
- Piped (TeamPiped) for the public API this app can use for YouTube search.

## Legal

This project is not affiliated with YouTube, Google, or any artist. You are responsible for the content you load and for complying with applicable terms and copyright law. See [YouTube](#youtube-read-this-first).

## License

Not chosen yet. Add a `LICENSE` file before accepting contributions or publishing widely (MIT is a common choice for a project like this).