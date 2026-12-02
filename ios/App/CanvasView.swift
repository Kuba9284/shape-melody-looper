import SwiftUI
import UIKit

/// The web `<canvas id="c">`. Redraws every display refresh. Backing resolution follows `min(screen scale, S.res)`
/// exactly like the web `DPR` (AGENTS.md section 8: never ignore S.res).
final class CanvasUIView: UIView {
    weak var model: GameModel?
    private var link: CADisplayLink?
    private var frameTime = 0.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true; backgroundColor = .black; contentMode = .redraw
        isMultipleTouchEnabled = false
        link = CADisplayLink(target: self, selector: #selector(tick))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link?.add(to: .main, forMode: .common)
    }
    required init?(coder: NSCoder) { fatalError() }

    deinit { link?.invalidate() }

    @objc private func tick() { if let link { frameTime = link.targetTimestamp }; setNeedsDisplay() }

    var dpr: Double { Double(contentScaleFactor) }

    override func draw(_ rect: CGRect) {
        guard let g = UIGraphicsGetCurrentContext() else { return }
        MainActor.assumeIsolated {
            guard let model else { g.setFillColor(UIColor.black.cgColor); g.fill(rect); return }
            model.drawFrame(g, size: bounds.size, webDPR: dpr, host: frameTime > 0 ? frameTime : CACurrentMediaTime())
        }
    }
}

struct CanvasView: UIViewRepresentable {
    @ObservedObject var model: GameModel

    func makeUIView(context: Context) -> CanvasUIView {
        let v = CanvasUIView(frame: .zero)
        v.model = model
        return v
    }

    func updateUIView(_ v: CanvasUIView, context: Context) {
        v.model = model
        let scale = min(UIScreen.main.scale, CGFloat(model.S.res))
        if abs(v.contentScaleFactor - scale) > 0.01 { v.contentScaleFactor = scale; v.setNeedsDisplay() }
    }
}
