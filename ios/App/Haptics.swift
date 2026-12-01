import UIKit
import CoreHaptics
import SMLCore

/// Native-only feature (the web version cannot do this): every bounce taps the Taptic Engine.
///  - intensity follows the onset strength (loud hits hit harder), scaled by the Haptics setting
///  - sharpness follows the pitch (low notes feel round, high notes feel crisp)
///  - the main cube also gets a short soft "body" rumble under the tap; helper mini-cubes tap lighter and without it
/// Falls back to UIImpactFeedbackGenerator on hardware without CoreHaptics (most iPads). Nothing here touches layout.
@MainActor
final class Haptics {
    private var engine: CHHapticEngine?
    private let supported = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    private var lastMain = -1.0, lastHelper = -1.0
    private let impact = UIImpactFeedbackGenerator(style: .rigid)
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let select = UISelectionFeedbackGenerator()

    func start() {
        impact.prepare()
        guard supported, engine == nil else { return }
        do {
            let e = try CHHapticEngine()
            e.playsHapticsOnly = true
            e.isAutoShutdownEnabled = false
            e.resetHandler = { [weak self] in Task { @MainActor in try? self?.engine?.start() } }
            e.stoppedHandler = { [weak self] _ in Task { @MainActor in try? self?.engine?.start() } }
            try e.start()
            engine = e
        } catch { engine = nil }
    }

    func stop() { engine?.stop(completionHandler: nil); engine = nil }

    /// A tick for UI controls (settings, buttons).
    func tick() { select.selectionChanged() }

    /// `now` is any monotonically increasing clock in seconds; it only rate-limits so a 25-notes-a-second trill
    /// doesn't flood the engine (the Taptic Engine can't render taps closer than ~25 ms apart as separate events anyway).
    func hit(_ e: HitEvent, helper: Bool, level: Double, now: Double) {
        if level <= 0 { return }
        let gap = helper ? 0.055 : 0.028
        if helper { if now - lastHelper < gap { return }; lastHelper = now } else { if now - lastMain < gap { return }; lastMain = now }

        let base = clamp(0.35 + 0.3 * e.strength, 0.35, 1)
        let intensity = clamp(base * level * (helper ? 0.55 : 1), 0.05, 1)
        let octaves = log2(max(110, min(2000, e.freq)) / 110) / log2(2000.0 / 110)   // 0 ... 1 across ~4 octaves
        let sharp = clamp(0.25 + 0.75 * octaves, 0, 1)

        guard supported, let engine else {
            (helper ? soft : impact).impactOccurred(intensity: CGFloat(intensity))
            return
        }
        var events = [CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(intensity)),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(sharp))], relativeTime: 0)]
        if !helper {
            events.append(CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(intensity * 0.45)),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(sharp * 0.4))], relativeTime: 0.005, duration: 0.06))
        }
        do {
            let player = try engine.makePlayer(with: CHHapticPattern(events: events, parameters: []))
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            try? engine.start()   // engine may have been reclaimed by the system; the next hit retries
        }
    }
}
