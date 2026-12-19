import SwiftUI

@main
struct CozyglowApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @ObservedObject var state = AppState.shared

    var body: some Scene {
        MenuBarExtra {
            MenuContent(state: state)
        } label: {
            Image(systemName: state.anyEffectOn ? "snowflake.circle.fill" : "snowflake")
        }
        .menuBarExtraStyle(.menu)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        AppState.shared.restore()
    }
}

struct MenuContent: View {
    @ObservedObject var state: AppState

    var body: some View {
        Toggle("Neige ❄️", isOn: $state.snowOn)
        Toggle("Guirlande 💡", isOn: $state.garlandOn)
        Toggle("Réactif au son 🎵", isOn: $state.audioReactive)

        if state.snowOn {
            Button("Faire passer la déneigeuse 🚜") {
                state.triggerPlow()
            }
            Toggle("Mode construction du bonhomme ⛄", isOn: $state.buildMode)
            Button("Effacer le bonhomme") {
                state.clearSnowman()
            }
        }

        Divider()

        Menu("Thème") {
            ForEach(Theme.allCases) { theme in
                Button {
                    state.theme = theme
                } label: {
                    HStack {
                        Text(theme.displayName)
                        if state.theme == theme { Image(systemName: "checkmark") }
                    }
                }
            }
        }

        Button(state.wallpaperApplied ? "Restaurer mon fond d'écran" : "Mettre le fond d'écran de Noël") {
            state.toggleWallpaper()
        }

        Divider()

        Toggle("Lancer au démarrage", isOn: $state.launchAtLogin)

        Button("Quitter Cozyglow") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}
