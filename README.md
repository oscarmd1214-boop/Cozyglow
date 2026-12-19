# Cozyglow 🎄

Petite app **menu bar** macOS qui met de l'ambiance de Noël sur ton Mac. Projet perso original (écrit de zéro, aucun asset tiers).

## Fonctions
- ❄️ **Neige** qui tombe par-dessus l'écran (overlay transparent, click-through)
- 💡 **Guirlande** d'ampoules le long des bords de l'écran, scintillement doux
- 🎵 **Réactif au son** : les lumières pulsent au rythme de ce que joue ton Mac (ScreenCaptureKit — rien n'est enregistré, seul le niveau instantané est calculé)
- 🖼️ **Fond d'écran de Noël** généré au runtime (dégradé nuit + bokeh de lumières + neige), avec restauration de l'ancien
- 🎨 Thèmes : Classique, Blanc chaud, Arc-en-ciel, Glacé
- 🚀 Lancement au démarrage

## Build
Construit automatiquement sur **GitHub Actions** (voir `.github/workflows/build.yml`).
À chaque push sur `main`, le `.app` est zippé et dispo dans les *Artifacts* du run.
Pour une release téléchargeable : pousser un tag `vX.Y.Z`.

Localement (si Xcode installé) :
```sh
brew install xcodegen
xcodegen generate
open Cozyglow.xcodeproj
```

## Première ouverture (app non notarisée)
L'app est signée ad-hoc, pas notarisée. Au premier lancement :
```sh
xattr -dr com.apple.quarantine /Applications/Cozyglow.app
```
puis clic droit → Ouvrir. Autorise l'**enregistrement d'écran** (nécessaire pour capter le son système) si tu utilises le mode réactif au son.

## Permissions
- **Enregistrement d'écran** : requis par ScreenCaptureKit pour lire le niveau du son système (aucune image ni aucun son n'est stocké).

## Stack
SwiftUI `MenuBarExtra` · AppKit overlays · CAEmitterLayer · CoreGraphics · ScreenCaptureKit · SMAppService
