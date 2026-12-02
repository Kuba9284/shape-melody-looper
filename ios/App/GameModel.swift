import SwiftUI
import UIKit
import SMLCore

/// App state and orchestration: the web version's `useAudio`, `enterPlay`, `leave`, `rebuild`, `changed`, `toast`, `busy`.
@MainActor
final class GameModel: ObservableObject {
    @Published var S: Settings
    @Published var playing = false
    @Published var paused = false
    @Published var hudVisible = false
    @Published var sheetOpen = false
    @Published var title = ""
    @Published var busyText: String?
    @Published var busyProgress: Double?
    @Published var toastText: String?
    @Published var customImage: UIImage?
    @Published var cubeImage: UIImage?

    let audio = AudioEngine()
    let renderer = GameRenderer()
    let tex = Textures()
    let haptics = Haptics()

    private var analysis: Detector.Analysis?
    private var duration = 0.0
    private var rebuildTask: Task<Void, Never>?
    private var hudTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var buildGeneration = 0

    static let settingsKey = "sml.settings"
    static var imageURL: URL { URL.applicationSupportDirectory.appendingPathComponent("wall-image.jpg") }
    static var cubeImageURL: URL { URL.applicationSupportDirectory.appendingPathComponent("cube-image.jpg") }

    init() {
        if let d = UserDefaults.standard.data(forKey: Self.settingsKey), let s = try? JSONDecoder().decode(Settings.self, from: d) { S = s } else { S = Settings() }
        if let d = try? Data(contentsOf: Self.imageURL) { customImage = UIImage(data: d) }
        if let d = try? Data(contentsOf: Self.cubeImageURL) { cubeImage = UIImage(data: d) }
        if S.wallTex == "custom" && customImage == nil { S.wallTex = "plain" }
        if S.cubeTex == "custom" && cubeImage == nil { S.cubeTex = "plain" }
        tex.refresh(S, custom: customImage); tex.refreshCube(S, custom: cubeImage)
        audio.volume = Float(S.vol)
        renderer.onHit = { [weak self] e, helper in
            guard let self else { return }
            self.haptics.hit(e, helper: helper, level: self.S.haptics, now: CACurrentMediaTime())
        }
        audio.onInterrupted = { [weak self] in
            guard let self, self.playing, !self.paused else { return }
            self.togglePause()
        }
        audio.onRouteReset = { [weak self] in   // headphones unplugged, Bluetooth switched: restart cleanly from the top
            guard let self, self.playing else { return }
            self.restart()
        }
        haptics.start()
    }

    // MARK: persistence

    func saveSettings() {
        if let d = try? JSONEncoder().encode(S) { UserDefaults.standard.set(d, forKey: Self.settingsKey) }
    }

    // MARK: overlays

    func toast(_ m: String, seconds: Double = 3.8) {
        toastText = m
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { self?.toastText = nil }
        }
    }

    func setBusy(_ m: String?, _ p: Double? = nil) { busyText = m; busyProgress = p }

    func showHud() {
        hudVisible = true
        hudTask?.cancel()
        hudTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.2))
            if !Task.isCancelled, let self, !self.sheetOpen { self.hudVisible = false }
        }
    }

    func toggleHud() { if hudVisible { hudVisible = false; hudTask?.cancel() } else { showHud() } }

    // MARK: entry points

    func openFile(_ url: URL) {
        Task {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let name = url.deletingPathExtension().lastPathComponent
            setBusy("Reading file…")
            do {
                let d = try await Task.detached(priority: .userInitiated) { try AudioEngine.decode(url) }.value
                try await use(d, name: name)
            } catch {
                setBusy(nil)
                toast(message(for: error, fallback: "Couldn’t read that file. Try an .mp3 or .wav."))
            }
        }
    }

    func playDemo() {
        Task {
            setBusy("Making a demo song…")
            let d = await Task.detached(priority: .userInitiated) { AudioEngine.mono(Demo.make(), sampleRate: Demo.sampleRate) }.value
            do { try await use(d, name: "Demo melody") } catch {
                setBusy(nil)
                toast(message(for: error, fallback: "Couldn’t make the demo."))
            }
        }
    }

    private struct Fatal: Error { let text: String }

    private func message(for error: Error, fallback: String) -> String {
        switch error {
        case let f as Fatal: return f.text
        case AudioError.tooLong: return "That song is longer than 12 minutes."
        default: return fallback
        }
    }

    /// Web `useAudio`: analyze -> pick -> build -> enterPlay.
    private func use(_ d: DecodedAudio, name: String) async throws {
        audio.configureSession()
        let T = d.duration
        if T > 720 { throw AudioError.tooLong }
        setBusy("Finding the notes…", 0)
        let sens = S.sens
        let A: Detector.Analysis = await Task.detached(priority: .userInitiated) {
            let b = d.buffer, n = Int(b.frameLength), ch = Int(b.format.channelCount)
            let ptrs = (0..<ch).map { UnsafeBufferPointer(start: b.floatChannelData![$0], count: n) }
            return Detector.analyze(pointers: ptrs, sampleRate: b.format.sampleRate) { p in
                Task { @MainActor in self.busyProgress = p * 100 }
            }
        }.value
        let notes = Detector.pick(A, sens: sens, duration: T)
        if notes.count < 2 { throw Fatal(text: "Couldn’t find enough notes in that audio.") }
        setBusy("Carving the cave…")
        let settings = S
        let L = await Task.detached(priority: .userInitiated) { LayoutGenerator(notes: notes, duration: T, settings: settings).build() }.value
        guard let L else { throw Fatal(text: "Couldn’t fit a layout. Try a bigger note spacing in Settings.") }

        analysis = A; duration = T
        audio.load(d)
        audio.volume = Float(S.vol)
        renderer.setLayout(L, duration: T)
        title = name; playing = true; paused = false
        audio.play()
        showHud()
        setBusy(nil)
    }

    // MARK: transport

    func togglePause() {
        guard playing else { return }
        audio.togglePause(); paused = audio.isPaused; showHud()
    }

    func restart() {
        guard playing else { return }
        audio.play(); paused = false; renderer.reset(hard: true); showHud()
    }

    func leave() {
        audio.stop(); playing = false; paused = false; hudVisible = false; sheetOpen = false
        renderer.setLayout(nil, duration: 0)
    }

    // MARK: settings

    func set(_ key: String, _ value: SettingValue, rebuilds: Bool) {
        S[key] = value
        changed(key, rebuilds: rebuilds)
    }

    func changed(_ key: String, rebuilds: Bool) {
        saveSettings()
        if key == "vol" { audio.volume = Float(S.vol) }
        if ["wall", "wallTex", "floorTex"].contains(key) { tex.refresh(S, custom: customImage) }
        if ["cubeTex", "cubeColor"].contains(key) { tex.refreshCube(S, custom: cubeImage) }
        if rebuilds { scheduleRebuild() }
    }

    func resetSettings() {
        S = Settings(); saveSettings()
        audio.volume = Float(S.vol)
        tex.refresh(S, custom: customImage); tex.refreshCube(S, custom: cubeImage)
        scheduleRebuild()
    }

    /// Web `sched`/`rebuild`: re-pick onsets and rebuild the layout 350 ms after the last slider move, keeping the playhead.
    private func scheduleRebuild() {
        rebuildTask?.cancel()
        guard playing, let A = analysis else { return }
        rebuildTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self else { return }
            let settings = self.S, T = self.duration
            self.buildGeneration += 1
            let gen = self.buildGeneration
            let L: SMLCore.Layout? = await Task.detached(priority: .userInitiated) {
                let notes = Detector.pick(A, sens: settings.sens, duration: T)
                return LayoutGenerator(notes: notes, duration: T, settings: settings).build()
            }.value
            guard gen == self.buildGeneration, self.playing else { return }
            if let L { self.renderer.setLayout(L, duration: T, skipPast: self.audio.position) }
            else { self.toast("Couldn’t fit a layout. Try a bigger note spacing.") }
        }
    }

    // MARK: custom wall image

    func setCustomImage(_ img: UIImage?) {
        let img = img?.downscaled(maxSide: 1024)
        customImage = img
        if let img, let d = img.jpegData(compressionQuality: 0.85) {
            try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
            try? d.write(to: Self.imageURL)
            S.wallTex = "custom"
        } else {
            try? FileManager.default.removeItem(at: Self.imageURL)
            if S.wallTex == "custom" { S.wallTex = "plain" }
        }
        saveSettings(); tex.refresh(S, custom: customImage)
    }

    func setCubeImage(_ img: UIImage?) {
        let img = img?.downscaled(maxSide: 512)
        cubeImage = img
        if let img, let d = img.jpegData(compressionQuality: 0.9) {
            try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
            try? d.write(to: Self.cubeImageURL)
            S.cubeTex = "custom"
        } else {
            try? FileManager.default.removeItem(at: Self.cubeImageURL)
            if S.cubeTex == "custom" { S.cubeTex = "plain" }
        }
        saveSettings(); tex.refreshCube(S, custom: cubeImage)
    }

    // MARK: per-frame

    /// `host` is the display link's frame timestamp: one steady value per frame drives both the audio-clock smoothing and the camera.
    func drawFrame(_ g: CGContext, size: CGSize, webDPR: Double, host: Double) {
        let t = playing ? audio.clock(latencyMs: S.latency, host: host) : 0
        renderer.draw(g, size: size, now: host, t: t, paused: paused, S: S, tex: tex, webDPR: webDPR)
    }
}

extension UIImage {
    /// Shrinks big photos before they are stored and turned into textures (keeps memory and tile building cheap).
    func downscaled(maxSide: CGFloat) -> UIImage {
        let m = max(size.width, size.height)
        guard m > maxSide else { return self }
        let k = maxSide / m, target = CGSize(width: size.width * k, height: size.height * k)
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        return UIGraphicsImageRenderer(size: target, format: f).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}
