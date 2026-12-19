import AppKit

/// Génère un fond d'écran de Noël **original** (dégradé nuit + bokeh de lumières
/// + neige), l'applique à tous les écrans, et sait restaurer le précédent.
final class WallpaperManager {
    private var previous: [String: URL] = [:]   // screen id -> url

    func apply(theme: Theme) {
        snapshotCurrent()
        let ws = NSWorkspace.shared
        for screen in NSScreen.screens {
            let size = screen.frame.size
            guard let url = generateImage(size: size, theme: theme, screen: screen) else { continue }
            try? ws.setDesktopImageURL(url, for: screen, options: [:])
        }
    }

    func restore() {
        let ws = NSWorkspace.shared
        for screen in NSScreen.screens {
            guard let id = screenID(screen), let url = previous[id] else { continue }
            try? ws.setDesktopImageURL(url, for: screen, options: [:])
        }
    }

    private func snapshotCurrent() {
        let ws = NSWorkspace.shared
        for screen in NSScreen.screens {
            if let id = screenID(screen), let url = ws.desktopImageURL(for: screen) {
                previous[id] = url
            }
        }
    }

    private func screenID(_ screen: NSScreen) -> String? {
        guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        else { return nil }
        return num.stringValue
    }

    // MARK: Génération de l'image
    private func generateImage(size: NSSize, theme: Theme, screen: NSScreen) -> URL? {
        let scale = screen.backingScaleFactor
        let pxW = Int(size.width * scale)
        let pxH = Int(size.height * scale)
        guard pxW > 0, pxH > 0,
              let ctx = CGContext(data: nil, width: pxW, height: pxH,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }

        ctx.scaleBy(x: scale, y: scale)
        let rect = CGRect(origin: .zero, size: size)

        // Dégradé nuit cosy
        let topColor: CGColor
        let bottomColor: CGColor
        switch theme {
        case .icy:
            topColor = NSColor(srgbRed: 0.02, green: 0.05, blue: 0.14, alpha: 1).cgColor
            bottomColor = NSColor(srgbRed: 0.05, green: 0.14, blue: 0.28, alpha: 1).cgColor
        case .warm:
            topColor = NSColor(srgbRed: 0.10, green: 0.04, blue: 0.02, alpha: 1).cgColor
            bottomColor = NSColor(srgbRed: 0.28, green: 0.12, blue: 0.04, alpha: 1).cgColor
        default:
            topColor = NSColor(srgbRed: 0.03, green: 0.05, blue: 0.10, alpha: 1).cgColor
            bottomColor = NSColor(srgbRed: 0.10, green: 0.04, blue: 0.08, alpha: 1).cgColor
        }
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                 colors: [topColor, bottomColor] as CFArray,
                                 locations: [0, 1]) {
            ctx.drawLinearGradient(grad,
                                   start: CGPoint(x: 0, y: size.height),
                                   end: CGPoint(x: 0, y: 0), options: [])
        }

        // Bokeh de lumières festives (cercles flous)
        ctx.setBlendMode(.plusLighter)
        let colors = theme.bulbColors
        var seed: UInt64 = 0x9E3779B97F4A7C15
        func rnd() -> CGFloat {
            seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
            return CGFloat(seed % 10_000) / 10_000.0
        }
        for i in 0..<70 {
            let c = colors[i % colors.count].usingColorSpace(.sRGB)!
            let x = rnd() * size.width
            let y = rnd() * size.height * 0.95
            let r = 6 + rnd() * 48
            let a = 0.08 + rnd() * 0.30
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [
                                    NSColor(srgbRed: c.redComponent, green: c.greenComponent,
                                            blue: c.blueComponent, alpha: a).cgColor,
                                    NSColor(srgbRed: c.redComponent, green: c.greenComponent,
                                            blue: c.blueComponent, alpha: 0).cgColor
                                  ] as CFArray, locations: [0, 1]) {
                ctx.drawRadialGradient(g, startCenter: CGPoint(x: x, y: y), startRadius: 0,
                                       endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
            }
        }

        // Flocons statiques
        ctx.setBlendMode(.normal)
        for _ in 0..<120 {
            let x = rnd() * size.width
            let y = rnd() * size.height
            let r = 0.6 + rnd() * 2.2
            ctx.setFillColor(NSColor.white.withAlphaComponent(0.15 + rnd() * 0.5).cgColor)
            ctx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
        }

        guard let cgImage = ctx.makeImage() else { return nil }
        _ = rect

        // Écrit le PNG dans Application Support
        let fm = FileManager.default
        guard let dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Cozyglow", isDirectory: true) else { return nil }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("wallpaper-\(screenID(screen) ?? "0").png")

        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let data = rep.representation(using: .png, properties: [:]) else { return nil }
        do { try data.write(to: url); return url } catch { return nil }
    }
}
