import AppKit
import QuartzCore

/// Flocons de neige via CAEmitterLayer.
final class SnowView: NSView {
    private var emitter: CAEmitterLayer?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        emitter?.frame = bounds
        emitter?.emitterPosition = CGPoint(x: bounds.midX, y: bounds.maxY + 10)
        emitter?.emitterSize = CGSize(width: bounds.width, height: 1)
    }

    func start() {
        guard emitter == nil, let host = layer else { return }
        let e = CAEmitterLayer()
        e.frame = bounds
        e.emitterShape = .line
        e.emitterPosition = CGPoint(x: bounds.midX, y: bounds.maxY + 10)
        e.emitterSize = CGSize(width: bounds.width, height: 1)
        e.beginTime = CACurrentMediaTime()

        let flake = CAEmitterCell()
        flake.contents = SnowView.flakeImage().cgImage(forProposedRect: nil, context: nil, hints: nil)
        flake.birthRate = 18
        flake.lifetime = 20
        flake.velocity = 60
        flake.velocityRange = 40
        flake.emissionLongitude = .pi            // vers le bas
        flake.emissionRange = .pi / 8
        flake.yAcceleration = -25                // gravité (y pointe vers le haut en AppKit)
        flake.xAcceleration = 8
        flake.scale = 0.5
        flake.scaleRange = 0.4
        flake.spin = 0.4
        flake.spinRange = 1.0
        flake.alphaSpeed = -0.03
        e.emitterCells = [flake]

        host.addSublayer(e)
        emitter = e
    }

    func stop() {
        emitter?.birthRate = 0
        emitter?.removeFromSuperlayer()
        emitter = nil
    }

    private static func flakeImage() -> NSImage {
        let size = NSSize(width: 14, height: 14)
        let img = NSImage(size: size)
        img.lockFocus()
        let rect = NSRect(x: 2, y: 2, width: 10, height: 10)
        let path = NSBezierPath(ovalIn: rect)
        NSColor.white.withAlphaComponent(0.9).setFill()
        path.fill()
        img.unlockFocus()
        return img
    }
}
