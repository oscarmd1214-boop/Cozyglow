import AppKit

/// Guirlande d'ampoules le long des bords de l'écran.
/// Scintillement doux en continu ; l'intensité suit le niveau audio si activé.
final class GarlandView: NSView {
    private struct Bulb {
        var position: CGPoint
        var color: NSColor
        var phase: CGFloat      // décalage de scintillement
    }

    private var bulbs: [Bulb] = []
    private var theme: Theme = .classic
    private var timer: Timer?
    private var t: CGFloat = 0

    var needsLayoutBulbs = true
    var audioLevel: CGFloat = 0 {
        didSet { audioLevel = max(0, min(1, audioLevel)) }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        startTimer()
    }
    required init?(coder: NSCoder) { fatalError() }

    deinit { timer?.invalidate() }

    func setTheme(_ theme: Theme) {
        self.theme = theme
        needsLayoutBulbs = true
        needsDisplay = true
    }

    private func startTimer() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.0/30.0, repeats: true) { [weak self] _ in
            guard let self, !self.isHidden else { return }
            self.t += 0.06
            self.needsDisplay = true
        }
        RunLoop.main.add(timer!, forMode: .common)
    }

    private func layoutBulbs() {
        bulbs.removeAll()
        let colors = theme.bulbColors
        let spacing: CGFloat = 46
        var index = 0

        func addBulb(at p: CGPoint) {
            bulbs.append(Bulb(position: p,
                              color: colors[index % colors.count],
                              phase: CGFloat(index) * 0.7))
            index += 1
        }

        let w = bounds.width, h = bounds.height
        let margin: CGFloat = 16

        // Haut
        var x: CGFloat = margin
        while x <= w - margin { addBulb(at: CGPoint(x: x, y: h - margin)); x += spacing }
        // Bas
        x = margin
        while x <= w - margin { addBulb(at: CGPoint(x: x, y: margin)); x += spacing }
        // Gauche
        var y: CGFloat = margin + spacing
        while y <= h - margin - spacing { addBulb(at: CGPoint(x: margin, y: y)); y += spacing }
        // Droite
        y = margin + spacing
        while y <= h - margin - spacing { addBulb(at: CGPoint(x: w - margin, y: y)); y += spacing }

        needsLayoutBulbs = false
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        if needsLayoutBulbs { layoutBulbs() }

        ctx.clear(bounds)
        ctx.setBlendMode(.plusLighter)

        let audioBoost = audioLevel
        for b in bulbs {
            // Scintillement : base 0.45..1.0, amplifié par l'audio.
            let twinkle = 0.5 + 0.5 * sin(t + b.phase)
            let brightness = min(1.0, 0.45 + 0.35 * twinkle + 0.5 * audioBoost)
            let radius: CGFloat = 5 + 3 * brightness + 4 * audioBoost

            drawGlow(ctx: ctx, center: b.position, radius: radius,
                     color: b.color, brightness: brightness)
        }
    }

    private func drawGlow(ctx: CGContext, center: CGPoint, radius: CGFloat,
                          color: NSColor, brightness: CGFloat) {
        guard let rgb = color.usingColorSpace(.sRGB) else { return }
        let glowRadius = radius * 3.2

        let colors = [
            NSColor(srgbRed: rgb.redComponent, green: rgb.greenComponent,
                    blue: rgb.blueComponent, alpha: brightness).cgColor,
            NSColor(srgbRed: rgb.redComponent, green: rgb.greenComponent,
                    blue: rgb.blueComponent, alpha: 0).cgColor
        ] as CFArray
        let space = CGColorSpaceCreateDeviceRGB()
        guard let gradient = CGGradient(colorsSpace: space, colors: colors,
                                        locations: [0, 1]) else { return }
        // Halo
        ctx.drawRadialGradient(gradient,
                               startCenter: center, startRadius: 0,
                               endCenter: center, endRadius: glowRadius,
                               options: [])
        // Cœur lumineux
        ctx.setFillColor(NSColor(srgbRed: rgb.redComponent, green: rgb.greenComponent,
                                 blue: rgb.blueComponent, alpha: min(1, brightness + 0.2)).cgColor)
        ctx.fillEllipse(in: CGRect(x: center.x - radius/2, y: center.y - radius/2,
                                   width: radius, height: radius))
    }
}
