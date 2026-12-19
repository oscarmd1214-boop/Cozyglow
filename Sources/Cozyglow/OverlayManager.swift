import AppKit

/// Crée une fenêtre overlay transparente et click-through par écran,
/// contenant la neige et/ou la guirlande.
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
            guard let self else { return }
            self.rebuild()
        }
    }

    /// Fait passer la déneigeuse sur tous les écrans.
    func triggerPlow() {
        for w in windows { w.content.snow.triggerPlow() }
    }

    func setBuildMode(_ on: Bool) {
        for w in windows {
            w.ignoresMouseEvents = !on
            w.content.snow.setBuildMode(on)
        }
    }

    func clearSnowman() {
        for w in windows { w.content.snow.clearSnowman() }
    }

    private func startPlowTimer() {
        plowTimer?.invalidate()
        guard snow else { return }
        // Toutes les 35 minutes.
        plowTimer = Timer.scheduledTimer(withTimeInterval: 35 * 60, repeats: true) { [weak self] _ in
            self?.triggerPlow()
        }
    }

    private func stopPlowTimer() {
        plowTimer?.invalidate(); plowTimer = nil
    }

    func update(snow: Bool, garland: Bool, theme: Theme) {
        self.snow = snow
        self.garland = garland
        self.theme = theme
        rebuild()
    }

    func applyTheme(_ theme: Theme) {
        self.theme = theme
        for w in windows { w.content.setTheme(theme) }
    }

    func setAudioLevel(_ level: CGFloat) {
        for w in windows { w.content.garland.audioLevel = level }
    }

    private func rebuild() {
        for w in windows { w.orderOut(nil) }
        windows.removeAll()

        guard snow || garland else { stopPlowTimer(); return }

        for screen in NSScreen.screens {
            let win = OverlayWindow(screen: screen)
            win.content.snow.attach(screen: screen)
            win.content.configure(snow: snow, garland: garland, theme: theme)
            win.orderFrontRegardless()
            windows.append(win)
        }
        startPlowTimer()
    }
}

final class OverlayWindow: NSWindow {
    let content: OverlayContentView

    init(screen: NSScreen) {
        content = OverlayContentView(frame: CGRect(origin: .zero, size: screen.frame.size))
        super.init(contentRect: screen.frame,
                   styleMask: .borderless,
                   backing: .buffered,
                   defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.maximumWindow)) - 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        setFrame(screen.frame, display: true)
        contentView = content
    }
}

/// Vue qui empile neige (dessous) et guirlande (dessus).
final class OverlayContentView: NSView {
    let snow = SnowView()
    let garland = GarlandView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        snow.frame = bounds
        garland.frame = bounds
        snow.autoresizingMask = [.width, .height]
        garland.autoresizingMask = [.width, .height]
        addSubview(snow)
        addSubview(garland)
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(snow showSnow: Bool, garland showGarland: Bool, theme: Theme) {
        snow.isHidden = !showSnow
        garland.isHidden = !showGarland
        garland.setTheme(theme)
        if showSnow { snow.start() } else { snow.stop() }
        garland.needsLayoutBulbs = true
        garland.needsDisplay = true
    }

    func setTheme(_ theme: Theme) {
        garland.setTheme(theme)
    }
}
