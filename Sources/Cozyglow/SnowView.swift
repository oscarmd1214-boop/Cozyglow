import AppKit
import QuartzCore
import CoreGraphics

/// Scène d'hiver : neige qui tombe + s'accumule sur le sol et sur le bord haut
/// des fenêtres / Dock / widgets (avec occlusion correcte), déneigeuse périodique,
/// bonhomme de neige à construire soi-même, et bouffée de neige au déplacement.
/// L'overlay est transparent et click-through, sauf en mode construction.
final class SnowView: NSView {

    // MARK: Modèle
    private struct Ledge {
        var number: Int
        var rect: CGRect
        var cgBounds: CGRect
        var cap: CGFloat = 0
    }
    private struct Ball { var x: CGFloat; var y: CGFloat; var r: CGFloat }

    /// back = sous les fenêtres (neige qui tombe, sol, déneigeuse).
    /// front = au-dessus (caps sur les bords, bonhomme, bouffées).
    enum Role { case back, front }
    var role: Role = .front

    private var screenFrame: CGRect = .zero
    private var ambient: CAEmitterLayer?

    // Sol
    private let bucketW: CGFloat = 6
    private var ground: [CGFloat] = []
    private var groundNoise: [CGFloat] = []

    // Fenêtres / Dock / widgets (+ ordre avant→arrière)
    private var ledges: [Int: Ledge] = [:]
    private var order: [Int] = []

    // Déneigeuse
    private var plowX: CGFloat = .nan
    private let plowSpeed: CGFloat = 260
    private var plowMound: CGFloat = 0

    // Bonhomme de neige (boules construites par l'utilisateur)
    private(set) var buildMode = false
    private var placedBalls: [Ball] = []
    private var rolling = false
    private var currentBall: Ball?
    private var lastRollX: CGFloat = 0

    private var renderTimer: Timer?
    private var pollTimer: Timer?
    private var lastTick = CACurrentMediaTime()
    private var snowing = false

    private let groundMax: CGFloat = 70
    private let capMax: CGFloat = 16
    private let accumRate: CGFloat = 4.0
    private let capRate: CGFloat = 1.6
    private let ballMaxR: CGFloat = 55
    private let ballStartR: CGFloat = 16

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .duringViewResize
    }
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Cycle de vie
    func attach(screen: NSScreen) {
        self.screenFrame = screen.frame
        rebuildGround()
    }

    override func layout() {
        super.layout()
        ambient?.frame = bounds
        ambient?.emitterPosition = CGPoint(x: bounds.midX, y: bounds.maxY + 10)
        ambient?.emitterSize = CGSize(width: bounds.width, height: 1)
        rebuildGround()
    }

    private func rebuildGround() {
        let n = max(1, Int(bounds.width / bucketW) + 1)
        if ground.count != n {
            ground = Array(repeating: 0, count: n)
            groundNoise = (0..<n).map { _ in 0.6 + CGFloat.random(in: 0...0.8) }
        }
    }

    func start() {
        guard !snowing else { return }
        snowing = true
        wantsLayer = true
        if role == .back { startAmbient() }
        lastTick = CACurrentMediaTime()
        renderTimer = Timer.scheduledTimer(withTimeInterval: 1.0/24.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(renderTimer!, forMode: .common)
        if role == .front {
            pollTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in self?.pollWindows() }
            RunLoop.main.add(pollTimer!, forMode: .common)
            pollWindows()
        }
    }

    func stop() {
        snowing = false
        renderTimer?.invalidate(); renderTimer = nil
        pollTimer?.invalidate(); pollTimer = nil
        ambient?.removeFromSuperlayer(); ambient = nil
        ledges.removeAll(); order.removeAll()
        ground = Array(repeating: 0, count: ground.count)
        plowX = .nan; plowMound = 0
        needsDisplay = true
    }

    func triggerPlow() {
        guard snowing, role == .back, plowX.isNaN else { return }
        plowX = -140; plowMound = 0
    }

    func setBuildMode(_ on: Bool) {
        buildMode = on
        rolling = false; currentBall = nil
        needsDisplay = true
    }

    func clearSnowman() { placedBalls.removeAll(); needsDisplay = true }

    // MARK: Neige ambiante
    private func startAmbient() {
        guard ambient == nil, let host = layer else { return }
        let e = CAEmitterLayer()
        e.frame = bounds
        e.zPosition = -1
        e.emitterShape = .line
        e.emitterPosition = CGPoint(x: bounds.midX, y: bounds.maxY + 10)
        e.emitterSize = CGSize(width: bounds.width, height: 1)
        let flake = CAEmitterCell()
        flake.contents = SnowView.flakeImage().cgImage(forProposedRect: nil, context: nil, hints: nil)
        flake.birthRate = 16; flake.lifetime = 22
        flake.velocity = 55; flake.velocityRange = 35
        flake.emissionLongitude = .pi; flake.emissionRange = .pi / 8
        flake.yAcceleration = -22; flake.xAcceleration = 6
        flake.scale = 0.5; flake.scaleRange = 0.4
        flake.spin = 0.3; flake.spinRange = 0.9
        e.emitterCells = [flake]
        host.addSublayer(e)
        ambient = e
    }

    private func spawnBurst(at rect: CGRect) {
        guard let host = layer else { return }
        let b = CAEmitterLayer()
        b.frame = bounds; b.zPosition = 10
        b.emitterShape = .line
        b.emitterPosition = CGPoint(x: rect.midX, y: rect.maxY)
        b.emitterSize = CGSize(width: rect.width, height: 1)
        let flake = CAEmitterCell()
        flake.contents = SnowView.flakeImage().cgImage(forProposedRect: nil, context: nil, hints: nil)
        flake.birthRate = 240; flake.lifetime = 1.4
        flake.velocity = 80; flake.velocityRange = 50
        flake.emissionLongitude = .pi; flake.emissionRange = .pi / 4
        flake.yAcceleration = -400
        flake.scale = 0.45; flake.scaleRange = 0.3; flake.alphaSpeed = -0.6
        b.emitterCells = [flake]
        host.addSublayer(b)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { b.birthRate = 0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { b.removeFromSuperlayer() }
    }

    // MARK: Détection fenêtres (positions + ordre)
    private func pollWindows() {
        guard snowing, role == .front else { return }
        let myPID = Int(ProcessInfo.processInfo.processIdentifier)
        guard let infos = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
        else { return }
        let primaryH = NSScreen.screens.first?.frame.height ?? bounds.height
        var seen = Set<Int>()
        var newOrder: [Int] = []

        for info in infos {   // front -> back
            guard let number = info[kCGWindowNumber as String] as? Int,
                  let pid = info[kCGWindowOwnerPID as String] as? Int, pid != myPID,
                  let bdict = info[kCGWindowBounds as String] as? [String: Any] else { continue }
            var cg = CGRect.zero
            guard CGRectMakeWithDictionaryRepresentation(bdict as CFDictionary, &cg) else { continue }
            if cg.width < 60 || cg.height < 24 { continue }
            let full = cg.width >= screenFrame.width * 0.97 && cg.height >= screenFrame.height * 0.9
            let menubar = cg.minY <= 2 && cg.width >= screenFrame.width * 0.9 && cg.height < 40
            if full || menubar { continue }

            let globalBottomY = primaryH - cg.maxY
            let local = CGRect(x: cg.minX - screenFrame.minX, y: globalBottomY - screenFrame.minY,
                               width: cg.width, height: cg.height)
            if local.maxX < 0 || local.minX > bounds.width { continue }
            if local.maxY < 0 || local.minY > bounds.height { continue }

            seen.insert(number); newOrder.append(number)
            if var existing = ledges[number] {
                if abs(existing.cgBounds.minX - cg.minX) > 2 || abs(existing.cgBounds.minY - cg.minY) > 2
                    || abs(existing.cgBounds.width - cg.width) > 2 || abs(existing.cgBounds.height - cg.height) > 2 {
                    if existing.cap > 2 {
                        spawnBurst(at: CGRect(x: existing.rect.minX, y: existing.rect.maxY,
                                              width: existing.rect.width, height: max(6, existing.cap)))
                    }
                    existing.cap = 0
                }
                existing.rect = local; existing.cgBounds = cg
                ledges[number] = existing
            } else {
                ledges[number] = Ledge(number: number, rect: local, cgBounds: cg, cap: 0)
            }
        }
        for key in ledges.keys where !seen.contains(key) { ledges.removeValue(forKey: key) }
        order = newOrder
    }

    // MARK: Animation
    private func tick() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(0.1, now - lastTick)); lastTick = now

        if snowing {
            if role == .back {
                for i in ground.indices where ground[i] < groundMax {
                    ground[i] = min(groundMax, ground[i] + accumRate * dt * groundNoise[i])
                }
            } else {
                for (k, var l) in ledges where l.cap < capMax {
                    l.cap = min(capMax, l.cap + capRate * dt); ledges[k] = l
                }
            }
        }

        if role == .back, !plowX.isNaN {
            plowX += plowSpeed * dt
            var cleared: CGFloat = 0
            for i in ground.indices {
                if CGFloat(i) * bucketW <= plowX { cleared += ground[i]; ground[i] = 0 }
            }
            plowMound = min(90, plowMound + cleared * 0.02) * 0.985
            if plowX > bounds.width + 160 { plowX = .nan; plowMound = 0 }
        }
        needsDisplay = true
    }

    // MARK: Rendu
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        if role == .back {
            drawGround(ctx)
            if !plowX.isNaN { drawPlow(ctx, x: plowX) }
        } else {
            drawCaps(ctx)
            drawSnowman(ctx)
            if buildMode { drawBuildHint(ctx) }
        }
    }

    private func snowWhite(_ a: CGFloat) -> CGColor { NSColor(srgbRed: 0.97, green: 0.98, blue: 1.0, alpha: a).cgColor }

    /// Découpe le contexte pour exclure l'union de rectangles (occlusion).
    private func clipExcluding(_ ctx: CGContext, _ rects: [CGRect]) {
        ctx.beginPath()
        ctx.addRect(bounds)
        for r in rects { ctx.addRect(r) }
        ctx.clip(using: .evenOdd)
    }

    private func drawGround(_ ctx: CGContext) {
        guard ground.count > 1 else { return }
        ctx.saveGState()
        clipExcluding(ctx, ledges.values.map { $0.rect })   // le sol ne recouvre pas fenêtres/Dock
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: 0))
        for i in ground.indices { path.addLine(to: CGPoint(x: CGFloat(i) * bucketW, y: ground[i])) }
        path.addLine(to: CGPoint(x: CGFloat(ground.count - 1) * bucketW, y: 0))
        path.closeSubpath()
        ctx.addPath(path); ctx.setFillColor(snowWhite(0.92)); ctx.fillPath()
        ctx.restoreGState()
    }

    private func drawCaps(_ ctx: CGContext) {
        // Du plus en arrière au plus en avant ; chaque cap découpé par les fenêtres devant lui.
        for idx in stride(from: order.count - 1, through: 0, by: -1) {
            guard let l = ledges[order[idx]], l.cap > 0.5 else { continue }
            let x = max(0, l.rect.minX)
            let w = min(bounds.width, l.rect.maxX) - x
            if w <= 0 { continue }
            ctx.saveGState()
            if idx > 0 {
                let occluders = (0..<idx).compactMap { ledges[order[$0]]?.rect }
                clipExcluding(ctx, occluders)
            }
            let capRect = CGRect(x: x, y: l.rect.maxY, width: w, height: l.cap)
            let p = CGPath(roundedRect: capRect, cornerWidth: min(4, l.cap/2),
                           cornerHeight: min(4, l.cap/2), transform: nil)
            ctx.addPath(p); ctx.setFillColor(snowWhite(0.95)); ctx.fillPath()
            ctx.restoreGState()
        }
    }

    // MARK: Bonhomme de neige construit par l'utilisateur
    private func drawBall(_ ctx: CGContext, _ b: Ball) {
        ctx.setFillColor(snowWhite(0.98))
        ctx.fillEllipse(in: CGRect(x: b.x - b.r, y: b.y - b.r, width: 2*b.r, height: 2*b.r))
        ctx.setStrokeColor(NSColor(white: 0.72, alpha: 0.6).cgColor); ctx.setLineWidth(1)
        ctx.strokeEllipse(in: CGRect(x: b.x - b.r, y: b.y - b.r, width: 2*b.r, height: 2*b.r))
    }

    private func drawSnowman(_ ctx: CGContext) {
        for b in placedBalls { drawBall(ctx, b) }

        // Décore la boule la plus haute en « tête » dès qu'il y en a au moins 3.
        if placedBalls.count >= 3, let head = placedBalls.max(by: { $0.y < $1.y }) {
            let o = CGPoint(x: head.x, y: head.y)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillEllipse(in: CGRect(x: o.x - head.r*0.35, y: o.y + head.r*0.15, width: 4, height: 4))
            ctx.fillEllipse(in: CGRect(x: o.x + head.r*0.2, y: o.y + head.r*0.15, width: 4, height: 4))
            ctx.setFillColor(NSColor.systemOrange.cgColor)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: o.x, y: o.y + head.r*0.02))
            ctx.addLine(to: CGPoint(x: o.x + head.r*0.9, y: o.y - head.r*0.1))
            ctx.addLine(to: CGPoint(x: o.x, y: o.y - head.r*0.18))
            ctx.closePath(); ctx.fillPath()
            // Chapeau
            ctx.setFillColor(NSColor(white: 0.1, alpha: 1).cgColor)
            ctx.fill(CGRect(x: o.x - head.r*0.8, y: o.y + head.r*0.75, width: head.r*1.6, height: 4))
            ctx.fill(CGRect(x: o.x - head.r*0.5, y: o.y + head.r*0.75 + 4, width: head.r, height: head.r*0.8))
        }

        // Boule en cours de roulage
        if let b = currentBall { drawBall(ctx, b) }
    }

    private func drawBuildHint(_ ctx: CGContext) {
        let text = "Mode construction : clique-glisse pour rouler une boule, empile-les ⛄"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let s = NSAttributedString(string: text, attributes: attrs)
        let sz = s.size()
        let pad: CGFloat = 10
        let box = CGRect(x: bounds.midX - sz.width/2 - pad, y: bounds.maxY - 70,
                         width: sz.width + 2*pad, height: sz.height + 2*pad)
        ctx.setFillColor(NSColor(white: 0, alpha: 0.5).cgColor)
        ctx.addPath(CGPath(roundedRect: box, cornerWidth: 10, cornerHeight: 10, transform: nil))
        ctx.fillPath()
        NSGraphicsContext.current?.saveGraphicsState()
        s.draw(at: CGPoint(x: box.minX + pad, y: box.minY + pad))
        NSGraphicsContext.current?.restoreGraphicsState()
    }

    private func groundAt(_ x: CGFloat) -> CGFloat {
        guard !ground.isEmpty else { return 0 }
        let i = max(0, min(ground.count - 1, Int(x / bucketW)))
        return ground[i]
    }

    // MARK: Souris (mode construction)
    override func mouseDown(with event: NSEvent) {
        guard buildMode else { return }
        let p = convert(event.locationInWindow, from: nil)
        rolling = true
        lastRollX = p.x
        currentBall = Ball(x: p.x, y: groundAt(p.x) + ballStartR, r: ballStartR)
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard buildMode, rolling, var b = currentBall else { return }
        let p = convert(event.locationInWindow, from: nil)
        let dx = abs(p.x - lastRollX)
        lastRollX = p.x
        b.r = min(ballMaxR, b.r + dx * 0.12)   // grossit en roulant
        b.x = p.x
        b.y = groundAt(p.x) + b.r
        currentBall = b
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard buildMode, rolling, var b = currentBall else { return }
        rolling = false
        // Empilage : se pose sur la boule la plus haute dont le x est proche.
        var restY = groundAt(b.x) + b.r
        for other in placedBalls where abs(other.x - b.x) < (b.r + other.r) * 0.75 {
            let top = other.y + other.r + b.r * 0.82
            if top > restY { restY = top; b.x = other.x }   // s'aligne sur la boule du dessous
        }
        b.y = restY
        placedBalls.append(b)
        currentBall = nil
        needsDisplay = true
    }

    // MARK: Déneigeuse (chasse-neige) vectorielle originale
    private func drawPlow(_ ctx: CGContext, x: CGFloat) {
        let baseY: CGFloat = 8
        if plowMound > 1 {
            ctx.setFillColor(snowWhite(0.95))
            ctx.beginPath()
            ctx.move(to: CGPoint(x: x + 34, y: baseY))
            ctx.addLine(to: CGPoint(x: x + 34 + plowMound, y: baseY))
            ctx.addQuadCurve(to: CGPoint(x: x + 34, y: baseY + plowMound*0.7),
                             control: CGPoint(x: x + 34 + plowMound*0.6, y: baseY + plowMound*0.6))
            ctx.closePath(); ctx.fillPath()
        }
        ctx.setFillColor(NSColor(srgbRed: 0.95, green: 0.72, blue: 0.08, alpha: 1).cgColor)
        ctx.fill(CGRect(x: x - 40, y: baseY + 14, width: 60, height: 26))
        ctx.fill(CGRect(x: x - 40, y: baseY + 40, width: 30, height: 24))
        ctx.setFillColor(NSColor(srgbRed: 0.6, green: 0.85, blue: 1.0, alpha: 1).cgColor)
        ctx.fill(CGRect(x: x - 36, y: baseY + 44, width: 20, height: 15))
        ctx.setFillColor(NSColor.systemOrange.cgColor)
        ctx.fillEllipse(in: CGRect(x: x - 28, y: baseY + 64, width: 7, height: 7))
        ctx.setFillColor(NSColor(srgbRed: 0.85, green: 0.1, blue: 0.12, alpha: 1).cgColor)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: x + 20, y: baseY + 6))
        ctx.addLine(to: CGPoint(x: x + 40, y: baseY))
        ctx.addLine(to: CGPoint(x: x + 40, y: baseY + 34))
        ctx.addLine(to: CGPoint(x: x + 24, y: baseY + 40))
        ctx.closePath(); ctx.fillPath()
        ctx.setFillColor(NSColor(white: 0.1, alpha: 1).cgColor)
        for wx in [x - 28, x + 6] { ctx.fillEllipse(in: CGRect(x: wx - 9, y: baseY, width: 18, height: 18)) }
        ctx.setFillColor(NSColor(white: 0.55, alpha: 1).cgColor)
        for wx in [x - 28, x + 6] { ctx.fillEllipse(in: CGRect(x: wx - 4, y: baseY + 5, width: 8, height: 8)) }
    }

    private static func flakeImage() -> NSImage {
        let size = NSSize(width: 14, height: 14)
        let img = NSImage(size: size)
        img.lockFocus()
        NSColor.white.withAlphaComponent(0.9).setFill()
        NSBezierPath(ovalIn: NSRect(x: 2, y: 2, width: 10, height: 10)).fill()
        img.unlockFocus()
        return img
    }
}
