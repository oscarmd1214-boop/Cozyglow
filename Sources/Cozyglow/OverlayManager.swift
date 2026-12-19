import AppKit

/// Gère deux couches d'overlay par écran :
///  - arrière (sous les fenêtres) : neige qui tombe, accumulation au sol, déneigeuse
///  - avant   (au-dessus)         : caps sur les bords, bonhomme, bouffées, guirlande
final class OverlayManager {
    private var windows: [OverlayWindow] = []
    private var snow = false
    private var garland = false
    private var theme: Theme = .classic
    private var screenObserver: NSObjectProtocol?
    private var plowTimer: Timer?

    init() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { [weak self] _ in
            self?.rebuild()
        }
    }

    private var backWindows: [OverlayWindow] { windows.filter { $0.role == .back } }
    private var frontWindows: [OverlayWindow] { windows.filter { $0.role == .front } }

    /// Fait passer la déneigeuse (couche arrière).
    func triggerPlow() {
        for w in backWindows { w.content.snow.triggerPlow() }
    }

    func setBuildMode(_ on: Bool) {
        for w in frontWindows {
            w.ignoresMouseEvents = !on
            w.content.snow.setBuildMode(on)
        }
    }

    func clearSnowman() {
        for w in frontWindows { w.content.snow.clearSnowman() }
    }

    private func startPlowTimer() {
        plowTimer?.invalidate()
        guard snow else { return }
        plowTimer = Timer.scheduledTimer(withTimeInterval: 35 * 60, repeats: true) { [weak self] _ in
            self?.triggerPlow()
        }
    }

    private func stopPlowTimer() { plowTimer?.invalidate(); plowTimer = nil }

    func update(snow: Bool, garland: Bool, theme: Theme) {
        self.snow = snow
        self.garland = garland
        self.theme = theme
        rebuild()
    }

    func applyTheme(_ theme: Theme) {
        self.theme = theme
        for w in frontWindows { w.content.setTheme(theme) }
    }

    func setAudioLevel(_ level: CGFloat) {
        for w in frontWindows { w.content.garland?.audioLevel = level }
    }

    private func rebuild() {
        for w in windows { w.orderOut(nil) }
        windows.removeAll()

        guard snow || garland else { stopPlowTimer(); return }

        for screen in NSScreen.screens {
            // Couche arrière : uniquement si la neige est active.
            if snow {
                let back = OverlayWindow(screen: screen, role: .back)
                back.content.snow.attach(screen: screen)
                back.content.configure(snow: true, garland: false, theme: theme)
                back.orderFrontRegardless()   // le niveau (-1) le garde sous les apps
                windows.append(back)
            }
            // Couche avant : dès que neige ou guirlande est active.
            let front = OverlayWindow(screen: screen, role: .front)
            front.content.snow.attach(screen: screen)
            front.content.configure(snow: snow, garland: garland, theme: theme)
            front.orderFrontRegardless()
            windows.append(front)
        }
        startPlowTimer()
    }
}

final class OverlayWindow: NSWindow {
    let role: SnowView.Role
    let content: OverlayContentView

    init(screen: NSScreen, role: SnowView.Role) {
        self.role = role
        content = OverlayContentView(frame: CGRect(origin: .zero, size: screen.frame.size), role: role)
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        switch role {
        case .back:
            // Sous les fenêtres d'apps, au-dessus du bureau/icônes.
            level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.normalWindow)) - 1)
        case .front:
            level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.maximumWindow)) - 1)
        }
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        setFrame(screen.frame, display: true)
        contentView = content
    }

    override var canBecomeKey: Bool { !ignoresMouseEvents }
}

/// Contenu d'une couche : neige (selon le rôle) et, pour la couche avant, la guirlande.
final class OverlayContentView: NSView {
    let snow: SnowView
    let garland: GarlandView?

    init(frame frameRect: NSRect, role: SnowView.Role) {
        snow = SnowView(frame: frameRect)
        snow.role = role
        garland = (role == .front) ? GarlandView(frame: frameRect) : nil
        super.init(frame: frameRect)
        wantsLayer = true
        snow.frame = bounds
        snow.autoresizingMask = [.width, .height]
        addSubview(snow)
        if let g = garland {
            g.frame = bounds
            g.autoresizingMask = [.width, .height]
            addSubview(g)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(snow showSnow: Bool, garland showGarland: Bool, theme: Theme) {
        snow.isHidden = !showSnow
        if showSnow { snow.start() } else { snow.stop() }
        if let g = garland {
            g.isHidden = !showGarland
            g.setTheme(theme)
            g.needsLayoutBulbs = true
            g.needsDisplay = true
        }
    }

    func setTheme(_ theme: Theme) { garland?.setTheme(theme) }
}
