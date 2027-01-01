<p>
  <img src="assets/AppIcon-1024.png" width="96" alt="Matte app icon" />
</p>

# Matte

A tiny, zero-permission native macOS menu bar app that gives your screen a **static** matte film-grain texture (and optional subtle vignette) across every connected display.

Built with Swift, AppKit, Carbon hotkeys, and `SMAppService`. No Electron, no background timers, no Screen Recording permission, and no Dock icon.

## Features
- **Static & lightweight:** Generates a `512×512` tileable organic grain texture only when settings change (~0% CPU and negligible battery cost).
- **Retina-aware & click-through:** Scales cleanly to each monitor's `backingScaleFactor` and uses `ignoresMouseEvents = true` across Spaces and full-screen apps.
- **Presets:** One-click `Subtle`, `35mm`, `Night`, and `Heavy` looks.
- **Controls:** Intensity (`1%–30%`), Grain size (`0.75×–3.00×`), Tone (`Mono` / `Warm` / `Cool`), Vignette (`0%–25%`), and **New pattern** seed generator.
- **Per-app auto-pause:** Uses `NSWorkspace` (no extra permissions) to pause automatically in color-critical apps (Photos, Lightroom, Figma, DaVinci Resolve, Final Cut by default). Exclude or resume the currently active app with one click.
- **Screenshot & screen-share safe:** `sharingType = .none` is on by default so screenshots and calls stay crisp.
- **Launch at login:** Native macOS 13+ toggle via `SMAppService.mainApp`.
- **Global shortcut:** Press **`⌃⌥G`** anywhere to toggle Matte on or off.

## Requirements
- macOS 13.0 (Ventura) or newer
- Apple Silicon (`arm64`)

## Install from Releases
1. Download **`Matte-v1.1.2-macOS.dmg`** from the latest release on [SarveshRasal/Matte](https://github.com/SarveshRasal/Matte), open it, and drag **Matte.app** into **Applications**. *(Alternatively, download `Matte-v1.1.2-macOS.zip`, unzip it, and move `Matte.app` to `/Applications/`.)*
2. Because the release is **ad-hoc signed** (not Apple notarized), macOS Gatekeeper may block the first launch. Either allow it in **System Settings → Privacy & Security**, or run:

```zsh
xattr -dr com.apple.quarantine /Applications/Matte.app
open /Applications/Matte.app
```

Verify download checksums if you want:
```zsh
shasum -a 256 -c SHA256SUMS.txt
```

## Build from Source
Requires Xcode Command Line Tools (`swiftc`) and Python 3 with Pillow (`PIL`) for packaging the `.icns` icon.

```zsh
chmod +x build.sh
./build.sh
open Matte.app
```

## License
MIT — see [LICENSE](LICENSE).
