import AVFoundation
import UIKit

struct DecodedAudio: @unchecked Sendable {
    let buffer: AVAudioPCMBuffer
    var duration: Double { Double(buffer.frameLength) / buffer.format.sampleRate }
}

enum AudioError: Error { case unreadable, tooLong, empty }

/// Plays the song as a seamless loop and exposes the audio clock that drives the animation (AGENTS.md rule 5: audio is
/// the clock). The clock is the player node's render time, shifted back by the hardware output latency so what you
/// see lines up with what you hear (matters most on Bluetooth), plus the user's "Sync offset" setting.
@MainActor
final class AudioEngine {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private(set) var buffer: AVAudioPCMBuffer?
    private(set) var duration = 0.0
    private(set) var isPaused = false
    private var frozen = 0.0
    // Smoothed clock state: the player's render time only advances in audio-buffer steps (~10-20 ms), which made the
    // cube visibly shake. We free-run on the display clock and nudge towards the audio time instead.
    private var anchorAudio = 0.0, anchorHost = 0.0, needsSnap = true
    var onInterrupted: (() -> Void)?
    var onRouteReset: (() -> Void)?
    private var attached = false

    init() {
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            guard let v = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt, AVAudioSession.InterruptionType(rawValue: v) == .began else { return }
            Task { @MainActor in self?.onInterrupted?() }
        }
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.onRouteReset?() }
        }
    }

    var volume: Float {
        get { engine.mainMixerNode.outputVolume }
        set { engine.mainMixerNode.outputVolume = newValue }
    }

    /// Decode any format AVFoundation reads (mp3, wav, m4a, aac, flac, caf...) into one float buffer. Runs off the main thread.
    nonisolated static func decode(_ url: URL, maxSeconds: Double = 720) throws -> DecodedAudio {
        guard let file = try? AVAudioFile(forReading: url) else { throw AudioError.unreadable }
        let fmt = file.processingFormat
        if file.length <= 0 { throw AudioError.empty }
        if Double(file.length) / fmt.sampleRate > maxSeconds { throw AudioError.tooLong }
        guard let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(file.length)) else { throw AudioError.unreadable }
        do { try file.read(into: buf) } catch { throw AudioError.unreadable }
        return DecodedAudio(buffer: buf)
    }

    nonisolated static func mono(_ samples: [Float], sampleRate: Double) -> DecodedAudio {
        let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false)!
        let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(samples.count))!
        buf.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { buf.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        return DecodedAudio(buffer: buf)
    }

    func configureSession() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default)   // plays with the silent switch on, like the web `audioSession.type = 'playback'`
        try? s.setActive(true)
    }

    func load(_ d: DecodedAudio) {
        stop()
        buffer = d.buffer; duration = d.duration
        if attached { engine.disconnectNodeOutput(player) } else { engine.attach(player); attached = true }
        engine.connect(player, to: engine.mainMixerNode, format: d.buffer.format)
        engine.prepare()
    }

    func play() {
        guard let buffer else { return }
        configureSession()
        if !engine.isRunning { try? engine.start() }
        player.stop()
        player.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
        player.play()
        isPaused = false; frozen = 0; needsSnap = true
        UIApplication.shared.isIdleTimerDisabled = true   // the web version holds a screen wake lock
    }

    func togglePause() {
        guard buffer != nil else { return }
        if isPaused { player.play(); isPaused = false; needsSnap = true }
        else { frozen = anchorAudio; player.pause(); isPaused = true }
    }

    func stop() {
        player.stop(); isPaused = false; frozen = 0; needsSnap = true
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// Last position handed to the renderer (no state change), for code that only needs "where are we".
    var position: Double { isPaused ? frozen : anchorAudio }

    /// Seconds into the song, 0 ..< duration, as the listener hears it. `host` is the timestamp of the frame being drawn
    /// (CADisplayLink time), so the position advances by exactly one frame interval per frame.
    func clock(latencyMs: Double, host: Double = CACurrentMediaTime()) -> Double {
        guard duration > 0 else { return 0 }
        if isPaused { return frozen }
        guard let raw = rawClock(latencyMs: latencyMs) else { return anchorAudio }
        if needsSnap {
            anchorAudio = raw; anchorHost = host; needsSnap = false
            return anchorAudio
        }
        let step = max(0, min(0.25, host - anchorHost))      // never run backwards, never leap on a stalled frame
        var predicted = anchorAudio + step
        var err = raw - predicted
        err -= duration * (err / duration).rounded()           // shortest way round the loop
        if abs(err) > 0.12 { predicted = raw }                 // seek, loop wrap or big latency change: jump
        else { predicted += err * 0.06 }                       // otherwise glide: absorbs the buffer-sized steps
        anchorHost = host
        anchorAudio = predicted.truncatingRemainder(dividingBy: duration)
        if anchorAudio < 0 { anchorAudio += duration }
        return anchorAudio
    }

    private func rawClock(latencyMs: Double) -> Double? {
        guard let nt = player.lastRenderTime, nt.isSampleTimeValid, let pt = player.playerTime(forNodeTime: nt) else { return nil }
        let raw = Double(pt.sampleTime) / pt.sampleRate - AVAudioSession.sharedInstance().outputLatency + latencyMs / 1000
        if raw <= 0 { return 0 }
        return raw.truncatingRemainder(dividingBy: duration)
    }
}
