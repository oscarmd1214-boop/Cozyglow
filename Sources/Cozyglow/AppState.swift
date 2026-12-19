import AppKit
import Combine
import ServiceManagement

enum Theme: String, CaseIterable, Identifiable {
    case classic, warm, rainbow, icy
    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .classic: return "Classique (rouge/vert/or)"
        case .warm:    return "Blanc chaud"
        case .rainbow: return "Arc-en-ciel"
        case .icy:     return "Glacé (bleu/blanc)"
        }
    }

    /// Couleurs des ampoules de la guirlande, en boucle.
    var bulbColors: [NSColor] {
        switch self {
        case .classic:
            return [NSColor(srgbRed: 0.90, green: 0.12, blue: 0.16, alpha: 1),
                    NSColor(srgbRed: 0.10, green: 0.70, blue: 0.30, alpha: 1),
                    NSColor(srgbRed: 1.00, green: 0.82, blue: 0.25, alpha: 1),
                    NSColor(srgbRed: 0.20, green: 0.45, blue: 0.95, alpha: 1)]
        case .warm:
            return [NSColor(srgbRed: 1.00, green: 0.86, blue: 0.62, alpha: 1),
                    NSColor(srgbRed: 1.00, green: 0.78, blue: 0.45, alpha: 1)]
        case .rainbow:
            return (0..<8).map { NSColor(hue: CGFloat($0)/8.0, saturation: 0.85, brightness: 1, alpha: 1) }
        case .icy:
            return [NSColor(srgbRed: 0.55, green: 0.80, blue: 1.00, alpha: 1),
                    NSColor(srgbRed: 0.90, green: 0.96, blue: 1.00, alpha: 1),
                    NSColor(srgbRed: 0.30, green: 0.60, blue: 0.95, alpha: 1)]
        }
    }
}

final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var snowOn = false       { didSet { persist(); refresh() } }
    @Published var garlandOn = false    { didSet { persist(); refresh() } }
    @Published var audioReactive = false { didSet { persist(); refreshAudio() } }
    @Published var theme: Theme = .classic { didSet { persist(); overlay.applyTheme(theme) } }
    @Published var launchAtLogin = false { didSet { applyLaunchAtLogin() } }
    @Published var wallpaperApplied = false

    private let overlay = OverlayManager()
    private let audio = AudioEngine()
    private let wallpaper = WallpaperManager()
    private var cancellable: AnyCancellable?

    var anyEffectOn: Bool { snowOn || garlandOn }

    private init() {
        // Le niveau audio pilote l'intensité de la guirlande.
        cancellable = audio.$level
            .receive(on: RunLoop.main)
            .sink { [weak self] lvl in self?.overlay.setAudioLevel(lvl) }
    }

    func restore() {
        let d = UserDefaults.standard
        if let raw = d.string(forKey: "theme"), let t = Theme(rawValue: raw) { theme = t }
        snowOn = d.bool(forKey: "snowOn")
        garlandOn = d.bool(forKey: "garlandOn")
        audioReactive = d.bool(forKey: "audioReactive")
        launchAtLogin = currentLoginState()
        refresh()
        refreshAudio()
    }

    private func persist() {
        let d = UserDefaults.standard
        d.set(snowOn, forKey: "snowOn")
        d.set(garlandOn, forKey: "garlandOn")
        d.set(audioReactive, forKey: "audioReactive")
        d.set(theme.rawValue, forKey: "theme")
    }

    private func refresh() {
        overlay.update(snow: snowOn, garland: garlandOn, theme: theme)
    }

    private func refreshAudio() {
        if audioReactive {
            audio.start()
        } else {
            audio.stop()
            overlay.setAudioLevel(0) // retour à l'animation douce par défaut
        }
    }

    @Published var buildMode = false { didSet { overlay.setBuildMode(buildMode) } }

    func triggerPlow() {
        overlay.triggerPlow()
    }

    func clearSnowman() {
        overlay.clearSnowman()
    }

    func toggleWallpaper() {
        if wallpaperApplied {
            wallpaper.restore()
            wallpaperApplied = false
        } else {
            wallpaper.apply(theme: theme)
            wallpaperApplied = true
        }
    }

    // MARK: Lancement au démarrage
    private func currentLoginState() -> Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        }
        return false
    }

    private func applyLaunchAtLogin() {
        guard #available(macOS 13.0, *) else { return }
        do {
            if launchAtLogin {
                if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
            } else {
                if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            }
        } catch {
            NSLog("Cozyglow: launch-at-login error \(error)")
        }
    }
}
