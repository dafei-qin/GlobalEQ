<p align="center">
  <img src="Resources/AppIcon.png" width="128" alt="GlobalEQ icon">
</p>

<h1 align="center">GlobalEQ</h1>

<p align="center">
  A lightweight, native, system-wide equalizer and per-app volume mixer for macOS.<br>
  No kernel extensions, no virtual audio drivers. Built on Core Audio Process Taps.
</p>

<p align="center">
  <b>English</b> | <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <img alt="macOS 14.2+" src="https://img.shields.io/badge/macOS-14.2%2B-blue">
  <img alt="Swift 5.10" src="https://img.shields.io/badge/Swift-5.10-orange">
  <img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-green">
</p>

<p align="center">
  <img src="docs/screenshot-eq.png" width="49%" alt="Equalizer">
  <img src="docs/screenshot-mixer.png" width="49%" alt="App Volume">
</p>

## Features

**System-wide equalizer**

- 10-band parametric EQ (32 Hz to 16 kHz, ±12 dB) applied to everything your Mac plays.
- Preamp plus a soft limiter to prevent clipping when boosting.
- Live frequency response curve.
- 17 built-in presets (Bass Booster, Vocal Booster, Loudness, Rock, Jazz, Late Night, ...) and unlimited custom presets.
- Works with any output: built-in speakers, USB DACs, AirPlay and Bluetooth headphones. Follows the system default output, or pin a specific device.

**Per-app volume (like the Windows Volume Mixer)**

- Lists every app that is currently playing audio, with its icon.
- Independent volume (0 to 150%) and mute for each app.
- Settings are remembered by bundle ID and reapplied automatically the next time the app plays sound.
- Helper processes (e.g. browser renderers, WebKit content) are grouped under their parent app.

**Native and lightweight**

- Pure Swift / SwiftUI + AppKit, a single small binary.
- Menu bar icon for quick access, optional Launch at Login.
- English and Simplified Chinese UI. Follows the macOS language automatically, or switch manually at any time.
- Real-time audio thread is lock-free and allocation-free.
- All processing happens locally in real time. Nothing is recorded or uploaded.

## Requirements

- macOS 14.2 (Sonoma) or later. The Core Audio Process Tap API does not exist on earlier versions.
- Apple Silicon or Intel.
- Xcode 15.2+ or the Swift 5.10 command line toolchain to build from source.

## Download

Grab `GlobalEQ-<version>.zip` from the [Releases](https://github.com/dafei-qin/GlobalEQ/releases) page, unzip it and move `GlobalEQ.app` to `/Applications`.

The app is ad-hoc signed (not notarized), so on first launch macOS may say it cannot verify the developer. Right-click the app and choose **Open**, or run:

```bash
xattr -dr com.apple.quarantine /Applications/GlobalEQ.app
```

## Build from Source

```bash
git clone https://github.com/dafei-qin/GlobalEQ.git
cd GlobalEQ
./build.sh
cp -R dist/GlobalEQ.app /Applications/
open /Applications/GlobalEQ.app
```

`build.sh` compiles a release build with SwiftPM, assembles `dist/GlobalEQ.app` and signs it ad-hoc. Use `UNIVERSAL=1 ./build.sh` to build a universal (Apple Silicon + Intel) binary.

For development you can also run it directly:

```bash
swift run -c release
```

### First launch

1. macOS will ask for permission to capture system audio. Click **Allow**. GlobalEQ needs this to process the sound of other apps.
2. If you dismissed the prompt, go to **System Settings → Privacy & Security → Screen & System Audio Recording → System Audio Recording Only**, enable GlobalEQ, then restart the app. The **Audio Capture Permission…** button in the app opens this page.
3. Each new ad-hoc signed build counts as a different app to macOS, so you may need to grant the permission again after updating.

## Usage

- **Equalizer tab**: drag the band sliders or pick a preset. Double-click a slider to reset it to 0 dB. Use **Save as Preset…** to store your own curve.
- **App Volume tab**: start playing audio in any app and it appears in the list. Adjust its slider, click the speaker icon to mute, or click ↺ to forget its saved setting.
- **Output**: choose *System Default Output* to follow macOS, or select a specific device.
- **Language**: use the 🌐 picker at the bottom of the window (or *Language* in the menu bar menu) to pick *Auto (System)*, *English* or *简体中文*. The change applies instantly.
- **Menu bar**: the slider icon in the menu bar toggles the EQ, switches presets and reopens the window. Closing the window keeps GlobalEQ running in the menu bar; use **Quit** to stop it.

## How It Works

```
 Apps ──▶ Process Taps (muted when tapped) ──▶ Private aggregate device
                                                     │
                                                     ▼
            Per-app gain ──▶ Mix ──▶ Preamp ──▶ 10× biquad EQ ──▶ Soft limiter
                                                     │
                                                     ▼
                                              Real output device
```

1. **Process taps.** GlobalEQ creates Core Audio process taps (`CATapDescription`, macOS 14.2+) with `muteBehavior = .mutedWhenTapped`, so the original sound is silenced and only the processed signal is heard. One global tap captures every app except the ones you have adjusted; each adjusted app gets its own tap so its gain can be applied separately.
2. **Aggregate device.** The taps and your real output device are combined into a private aggregate device with drift compensation. A single IOProc reads all tap streams and writes the processed result to the output.
3. **DSP.** Each tap stream is scaled by its app gain and mixed. The mix runs through a preamp, ten RBJ peaking biquads (Transposed Direct Form II, double precision, Q ≈ 1.41) and a `tanh` soft limiter. Gain changes are smoothed to avoid zipper noise.
4. **Real-time safety.** The audio callback never allocates or blocks; parameter updates are handed over with `os_unfair_lock_trylock`.
5. **Device changes.** GlobalEQ listens for default output and device list changes, and rebuilds the chain automatically (e.g. when you connect headphones). The output device's own input streams are disabled so Bluetooth headsets stay in high-quality A2DP mode instead of switching to hands-free mode.

## Project Structure

```
Sources/GlobalEQ/
├── GlobalEQApp.swift       App entry, window, main menu and menu bar item
├── Views.swift             Main window UI, EQ sliders and response curve
├── MixerView.swift         Per-app volume UI
├── EQModel.swift           State, persistence, presets and engine orchestration
├── AudioEngine.swift       Process taps, aggregate device and IOProc
├── EQProcessor.swift       Real-time DSP (biquads, mixing, limiter)
├── AppVolume.swift         Audio process discovery and app grouping
├── CoreAudioHelpers.swift  Core Audio property helpers and listeners
├── L10n.swift              English / Simplified Chinese strings and language switching
└── Presets.swift           Built-in presets
Resources/                  Info.plist, localized InfoPlist.strings and app icon
scripts/                    Icon generation scripts
build.sh                    Build and bundle script
```

### Regenerating the icon

```bash
swift scripts/draw_minimal_icon.swift light Resources/icon_source.png   # or: dark
./scripts/make_icon.sh
```

`make_icon.sh` crops `Resources/icon_source.png` into the macOS icon shape and produces `AppIcon.png` and `AppIcon.icns`. Alternative artwork lives in `Resources/icon_variants/`.

### Adding a language

UI strings live in `Sources/GlobalEQ/L10n.swift`. English text is used as the key, so a missing translation falls back to English. To add a language, add a case to `AppLanguage`, a dictionary of translations, and a matching `Resources/<lang>.lproj/InfoPlist.strings` for the system permission prompt.

## Settings

Preferences are stored in `UserDefaults` under the `com.globaleq.app` domain. To reset everything:

```bash
defaults delete com.globaleq.app
```

## Limitations

- Requires macOS 14.2+; there is no fallback for older systems.
- Output is processed as stereo. Multichannel (5.1/7.1) content is mixed down to stereo.
- Apps that use exclusive (hog) mode on a device bypass the taps.
- Boosting above 0 dB relies on the soft limiter; lower the preamp if you hear compression.

## Acknowledgements

Inspired by [eqMac](https://github.com/bitgapp/eqMac), [SoundSource](https://rogueamoeba.com/soundsource/) and [AudioCap](https://github.com/insidegui/AudioCap), the latter being a great reference for the Process Tap API.

## License

[MIT](LICENSE) © 2026 Dafei Qin
