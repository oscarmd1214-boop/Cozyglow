import AppKit
import QuartzCore
import CoreGraphics

/// Scène d'hiver : neige qui tombe + s'accumule sur le sol et sur le bord haut
/// des fenêtres / Dock / widgets, déneigeuse périodique, bonhomme de neige,
/// et bouffée de neige quand on déplace une fenêtre.
/// L'overlay est transparent et click-through : rien n'est bloqué.
final class SnowView: NSView {

    // MARK: Modèle
    private struct Ledge {
        var number: Int
        var rect: CGRect      // frame fenêtre en coords locales de la vue (origine bas-gauche)
        var cgBounds: CGRect  // bounds d'origine (coords CGWindow, top-left) pour détecter les mouvements
        var cap: CGFloat = 0  // épaisseur de neige posée sur le bord haut
    }

    private var screenFrame: CGRect = .zero
    private var ambient: CAEmitterLayer?

    // Sol : carte de hauteurs par godet
    private let bucketW: CGFloat = 6
    private var ground: [CGFloat] = []
    private var groundNoise: [CGFloat] = []

    // Fenêtres / Dock / widgets
    private var ledges: [Int: Ledge] = [:]

    // Déneigeuse
    private var plowX: CGFloat = .nan   // NaN = inactive
    private let plowSpeed: CGFloat = 260
    private var plowMound: CGFloat = 0

    // Bonhomme de neige
    private var snowmanCap: CGFloat = 0

    private var renderTimer: Timer?
    private var pollTimer: Timer?
    private var lastTick = CACurrentMediaTime()
    private var snowing = false

    // Réglages
    private let groundMax: CGFloat = 70
    private let capMax: CGFloat = 16
    private let accumRate: CGFloat = 4.0   // px/s sol
    private let capRate: CGFloat = 1.6     // px/s caps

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
        startAmbient()
        lastTick = CACurrentMediaTime()
        renderTimer = Timer.scheduledTimer(withTimeInterval: 1.0/24.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(renderTimer!, forMode: .common)
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            self?.pollWindows()
        }
        RunLoop.main.add(pollTimer!, forMode: .common)
        pollWindows()
    }

    func stop() {
        snowing = false
        renderTimer?.invalidate(); renderTimer = nil
        pollTimer?.invalidate(); pollTimer = nil
        ambient?.removeFromSuperlayer(); ambient = nil
        ledges.removeAll()
        ground = Array(repeating: 0, count: ground.count)
        plowX = .nan; plowMound = 0; snowmanCap = 0
        needsDisplay = true
    }

    /// Déclenche le passage de la déneigeuse.
    func triggerPlow() {
        guard snowing, plowX.isNaN else { return }
        plowX = -140
        plowMound = 0
    }

    // MARK: Neige ambiante (GPU)
    private func startAmbient() {
        guard ambient == nil, let host = layer else { return }
        let e = CAEmitterLayer()
        e.frame = bounds
        e.zPosition = -1          // derrière la scène dessinée
        e.emitterShape = .line
        e.emitterPosition = CGPoint(x: bounds.midX, y: bounds.maxY + 10)
        e.emitterSize = CGSize(width: bounds.width, height: 1)

        let flake = CAEmitterCell()
        flake.contents = SnowView.flakeImage().cgImage(forProposedRect: nil, context: nil, hints: nil)
        flake.birthRate = 14
        flake.lifetime = 20
        flake.velocity = 55
        flake.velocityRange = 35
        flake.emissionLongitude = .pi
        flake.emissionRange = .pi / 8
        flake.yAcceleration = -22
        flake.xAcceleration = 6
        flake.scale = 0.5
        flake.scaleRange = 0.4
        flake.spin = 0.3
        flake.spinRange = 0.9
        e.emitterCells = [flake]
        host.addSublayer(e)
        ambient = e
    }

    private func spawnBurst(at rect: CGRect) {
        guard let host = layer else { return }
        let b = CAEmitterLayer()
        b.frame = bounds
        b.zPosition = 10          // devant la scène
        b.emitterShape = .line
        b.emitterPosition = CGPoint(x: rect.midX, y: rect.maxY)
        b.emitterSize = CGSize(width: rect.width, height: 1)

        let flake = CAEmitterCell()
        flake.contents = SnowView.flakeImage().cgImage(forProposedRect: nil, context: nil, hints: nil)
        flake.birthRate = 240
        flake.lifetime = 1.4
        flake.velocity = 80
        flake.velocityRange = 50
        flake.emissionLongitude = .pi
        flake.emissionRange = .pi / 4
        flake.yAcceleration = -400
        flake.scale = 0.45
        flake.scaleRange = 0.3
        flake.alphaSpeed = -0.6
        b.emitterCells = [flake]
        host.addSublayer(b)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { b.birthRate = 0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { b.removeFromSuperlayer() }
    }

    // MARK: Détection des fenêtres (positions uniquement)
    private func pollWindows() {
        guard snowing else { return }
        let myPID = Int(ProcessInfo.processInfo.processIdentifier)
        guard let infos = CGWindowListCopyWindowInfo([.optionOnScreenOnly],
                                                     kCGNullWindowID) as? [[String: Any]] else { return }

        let primaryH = NSScreen.screens.first?.frame.height ?? bounds.height
        var seen = Set<Int>()

        for info in infos {
            guard let number = info[kCGWindowNumber as String] as? Int,
                  let pid = info[kCGWindowOwnerPID as String] as? Int, pid != myPID,
                  let bdict = info[kCGWindowBounds as String] as? [String: Any] else { continue }
            var cg = CGRect.zero
            guard CGRectMakeWithDictionaryRepresentation(bdict as CFDictionary, &cg) else { continue }
            if cg.width < 60 || cg.height < 24 { continue }
            // Ignore le bureau / fond plein écran et la barre de menus
            let full = cg.width >= screenFrame.width * 0.97 && cg.height >= screenFrame.height * 0.9
            let menubar = cg.minY <= 2 && cg.width >= screenFrame.width * 0.9 && cg.height < 40
            if full || menubar { continue }

            // CGWindow (top-left) -> AppKit global (bottom-left) -> local
            let globalBottomY = primaryH - cg.maxY
            let local = CGRect(x: cg.minX - screenFrame.minX,
                               y: globalBottomY - screenFrame.minY,
                               width: cg.width, height: cg.height)
            // Ne garde que ce qui touche cet écran
            if local.maxX < 0 || local.minX > bounds.width { continue }
            if local.maxY < 0 || local.minY > bounds.height { continue }

            seen.insert(number)
            if var existing = ledges[number] {
                if abs(existing.cgBounds.minX - cg.minX) > 2 || abs(existing.cgBounds.minY - cg.minY) > 2
                    || abs(existing.cgBounds.width - cg.width) > 2 || abs(existing.cgBounds.height - cg.height) > 2 {
                    // La fenêtre a bougé/redimensionné -> la neige tombe
                    let capRect = CGRect(x: existing.rect.minX, y: existing.rect.maxY,
                                         width: existing.rect.width, height: max(6, existing.cap))
                    if existing.cap > 2 { spawnBurst(at: capRect) }
                    existing.cap = 0
                }
                existing.rect = local
                existing.cgBounds = cg
                ledges[number] = existing
            } else {
                ledges[number] = Ledge(number: number, rect: local, cgBounds: cg, cap: 0)
            }
        }
        // Fenêtres disparues
        for key in ledges.keys where !seen.contains(key) { ledges.removeValue(forKey: key) }
    }

    // MARK: Boucle d'animation
    private func tick() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(0.1, now - lastTick))
        lastTick = now

        if snowing {
            // Accumulation sol
            for i in ground.indices {
                if ground[i] < groundMax {
                    ground[i] = min(groundMax, ground[i] + accumRate * dt * groundNoise[i])
                }
            }
            // Accumulation caps
            for (k, var l) in ledges {
                if l.cap < capMax { l.cap = min(capMax, l.cap + capRate * dt); ledges[k] = l }
            }
            if snowmanCap < 10 { snowmanCap = min(10, snowmanCap + capRate * dt) }
        }

        // Déneigeuse
        if !plowX.isNaN {
            plowX += plowSpeed * dt
            // Déblaie le sol derrière la lame
            let bladeX = plowX
            var cleared: CGFloat = 0
            for i in ground.indices {
                let cx = CGFloat(i) * bucketW
                if cx <= bladeX { cleared += ground[i]; ground[i] = 0 }
            }
            plowMound = min(90, plowMound + cleared * 0.02)
            plowMound *= 0.985
            if plowX > bounds.width + 160 { plowX = .nan; plowMound = 0 }
        }

        needsDisplay = true
    }

    // MARK: Rendu
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)

        drawGround(ctx)
        drawCaps(ctx)
        drawSnowman(ctx)
        if !plowX.isNaN { drawPlow(ctx, x: plowX) }
    }

    private func snowWhite(_ a: CGFloat) -> CGColor {
        NSColor(srgbRed: 0.97, green: 0.98, blue: 1.0, alpha: a).cgColor
    }

    private func drawGround(_ ctx: CGContext) {
        guard ground.count > 1 else { return }
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: 0))
        for i in ground.indices {
            let x = CGFloat(i) * bucketW
            path.addLine(to: CGPoint(x: x, y: ground[i]))
        }
        path.addLine(to: CGPoint(x: CGFloat(ground.count - 1) * bucketW, y: 0))
        path.closeSubpath()
        ctx.addPath(path)
        ctx.setFillColor(snowWhite(0.92))
        ctx.fillPath()
    }

    private func drawCaps(_ ctx: CGContext) {
        ctx.setFillColor(snowWhite(0.95))
        for l in ledges.values where l.cap > 0.5 {
            let r = l.rect
            let x = max(0, r.minX)
            let w = min(bounds.width, r.maxX) - x
            if w <= 0 { continue }
            let capRect = CGRect(x: x, y: r.maxY, width: w, height: l.cap)
            let p = CGPath(roundedRect: capRect, cornerWidth: min(4, l.cap/2),
                           cornerHeight: min(4, l.cap/2), transform: nil)
            ctx.addPath(p); ctx.fillPath()
        }
    }

    private func snowmanOrigin() -> CGPoint { CGPoint(x: 120, y: 30) }

    private func drawSnowman(_ ctx: CGContext) {
        let o = snowmanOrigin()
        func ball(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) {
            ctx.setFillColor(snowWhite(0.98))
            ctx.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: 2*r, height: 2*r))
            ctx.setStrokeColor(NSColor(white: 0.75, alpha: 0.6).cgColor)
            ctx.setLineWidth(1)
            ctx.strokeEllipse(in: CGRect(x: cx - r, y: cy - r, width: 2*r, height: 2*r))
        }
        ball(o.x, o.y + 26, 26)   // base
        ball(o.x, o.y + 64, 19)   // ventre
        ball(o.x, o.y + 94, 14)   // tête
        // Yeux + bouche (charbon)
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.fillEllipse(in: CGRect(x: o.x - 5, y: o.y + 97, width: 3, height: 3))
        ctx.fillEllipse(in: CGRect(x: o.x + 2, y: o.y + 97, width: 3, height: 3))
        // Carotte
        ctx.setFillColor(NSColor.systemOrange.cgColor)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: o.x, y: o.y + 93))
        ctx.addLine(to: CGPoint(x: o.x + 14, y: o.y + 91))
        ctx.addLine(to: CGPoint(x: o.x, y: o.y + 89))
        ctx.closePath(); ctx.fillPath()
        // Boutons
        ctx.setFillColor(NSColor.black.cgColor)
        for dy in stride(from: CGFloat(58), through: 70, by: 6) {
            ctx.fillEllipse(in: CGRect(x: o.x - 1.5, y: o.y + dy, width: 3, height: 3))
        }
        // Chapeau
        ctx.setFillColor(NSColor(white: 0.1, alpha: 1).cgColor)
        ctx.fill(CGRect(x: o.x - 16, y: o.y + 104, width: 32, height: 4))
        ctx.fill(CGRect(x: o.x - 10, y: o.y + 108, width: 20, height: 16))
        // Petit tas de neige sur le chapeau
        if snowmanCap > 0.5 {
            ctx.setFillColor(snowWhite(0.95))
            ctx.fill(CGRect(x: o.x - 10, y: o.y + 124, width: 20, height: snowmanCap))
        }
    }

    /// Déneigeuse (chasse-neige) vectorielle, originale.
    private func drawPlow(_ ctx: CGContext, x: CGFloat) {
        let baseY: CGFloat = 8
        // Tas poussé devant la lame
        if plowMound > 1 {
            ctx.setFillColor(snowWhite(0.95))
            ctx.beginPath()
            ctx.move(to: CGPoint(x: x + 34, y: baseY))
            ctx.addLine(to: CGPoint(x: x + 34 + plowMound, y: baseY))
            ctx.addQuadCurve(to: CGPoint(x: x + 34, y: baseY + plowMound*0.7),
                             control: CGPoint(x: x + 34 + plowMound*0.6, y: baseY + plowMound*0.6))
            ctx.closePath(); ctx.fillPath()
        }
        // Corps
        ctx.setFillColor(NSColor(srgbRed: 0.95, green: 0.72, blue: 0.08, alpha: 1).cgColor) // jaune chantier
        ctx.fill(CGRect(x: x - 40, y: baseY + 14, width: 60, height: 26))
        // Cabine
        ctx.fill(CGRect(x: x - 40, y: baseY + 40, width: 30, height: 24))
        ctx.setFillColor(NSColor(srgbRed: 0.6, green: 0.85, blue: 1.0, alpha: 1).cgColor) // vitre
        ctx.fill(CGRect(x: x - 36, y: baseY + 44, width: 20, height: 15))
        // Gyrophare
        ctx.setFillColor(NSColor.systemOrange.cgColor)
        ctx.fillEllipse(in: CGRect(x: x - 28, y: baseY + 64, width: 7, height: 7))
        // Lame (blade) inclinée devant
        ctx.setFillColor(NSColor(srgbRed: 0.85, green: 0.1, blue: 0.12, alpha: 1).cgColor)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: x + 20, y: baseY + 6))
        ctx.addLine(to: CGPoint(x: x + 40, y: baseY))
        ctx.addLine(to: CGPoint(x: x + 40, y: baseY + 34))
        ctx.addLine(to: CGPoint(x: x + 24, y: baseY + 40))
        ctx.closePath(); ctx.fillPath()
        // Roues
        ctx.setFillColor(NSColor(white: 0.1, alpha: 1).cgColor)
        for wx in [x - 28, x + 6] {
            ctx.fillEllipse(in: CGRect(x: wx - 9, y: baseY, width: 18, height: 18))
        }
        ctx.setFillColor(NSColor(white: 0.55, alpha: 1).cgColor)
        for wx in [x - 28, x + 6] {
            ctx.fillEllipse(in: CGRect(x: wx - 4, y: baseY + 5, width: 8, height: 8))
        }
    }

    // MARK: Flocon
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
