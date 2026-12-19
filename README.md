# AirEQ Pro — Native iOS Pro Equalizer, CarPlay & AUv3 Studio App

A native SwiftUI + `AVAudioEngine` + `Accelerate` + `CarPlay` + `AUv3` equalizer crafted for the **iPhone Air** 6.5" ProMotion display.

---

## Important Note About Spotify + CarPlay on iOS

Apple's iOS audio sandbox strictly isolates every app's audio stream — **no third-party iOS app can intercept or apply real-time EQ directly to Spotify's encrypted DRM stream** over CarPlay, Bluetooth, or USB.

**AirEQ Pro solves this practically in three ways:**
1. **Direct CarPlay Lossless/Local Playback:** Import FLAC, WAV, MP3, M4A, or AIFF files from iCloud Drive / Files and play them straight through AirEQ Pro's 10-band Parametric EQ + Dynamics Compressor + True-Peak Limiter with native **CarPlay dashboard controls**.
2. **Live Spotify 6-Band & Car Head-Unit Curve Translator (`CarPlay` tab):** Sculpt your exact cabin sound in the car using the built-in **Pink Noise / Sweep calibration generator** or local tracks, then let AirEQ Pro analytically translate your 10-band curve into **Spotify iOS's exact 6-band EQ** (`60 Hz, 150 Hz, 400 Hz, 1 kHz, 2.4 kHz, 15 kHz`) AND your **car head unit's 3-band Bass/Mid/Treble** with one-tap copy.
3. **AUv3 Audio Unit Plugin (`AirEQProAU`):** Load the exact same 10-band Parametric EQ & Dynamics processor inside GarageBand, AUM, Cubasis, or Logic Pro for iOS.

> **Hardware Tip for System-Wide Spotify PEQ:** If you ever want live 10-band Parametric EQ applied directly to Spotify audio in your car (via AUX/USB or Bluetooth), pair a pocket hardware DSP DAC such as a **Qudelix-5K** with your iPhone Air.

---

## Features

- **Interactive 10-Band Parametric EQ + Live 60fps FFT Spectrum:**
  - Drag nodes directly on a 120Hz ProMotion SwiftUI Canvas (Frequency 20 Hz – 20 kHz, Gain ±18 dB, Q 0.3 – 12.0)
  - 5 filter types per band: Bell (`PK`), Low Shelf (`LS`), High Shelf (`HS`), Low Pass (`LP`), High Pass (`HP`)
  - Exact RBJ Audio EQ Cookbook transfer curve plotting + Pre-EQ ghost spectrum + Peak Hold trace
  - Double-tap any node to snap to 0 dB with iPhone Air Taptic Engine center detents
- **10-Band ISO Graphic EQ Mode:** Tactile vertical faders (`31 Hz – 16 kHz`) with 0 dB & ±3/6/12 dB haptic detents
- **Preamp, Dynamics Compressor & True-Peak Limiter:**
  - Input Preamp (±18 dB) + automatic RMS Auto-Gain Compensation
  - Soft-knee Dynamics Compressor with real-time Transfer Curve visualizer & Gain Reduction meter
  - True-Peak Brickwall Limiter (`-6.0` to `-0.1 dBTP`) to prevent factory CarPlay head-unit clipping
- **Real-Time Studio Metering:** Stereo L/R Peak & RMS dBFS meters, ITU-R BS.1770 K-weighted Momentary & Short-Term LUFS, Gain Reduction (dB), and Clip alert
- **A/B Compare, Undo/Redo & Preset Manager:**
  - Instant Slot A / Slot B switching + `A→B` / `B→A` copy
  - 40-step Undo/Redo history
  - Built-in CarPlay Cabin presets (*CarPlay Cabin Flat*, *Highway Road Noise Comp*, *Factory Door Speakers Fix*, *Subwoofer Tight & Punchy*, *Vocal & Podcast Clarity*, *Late Night Loudness*) + JSON Import/Export
- **Native CarPlay Audio Scene (`CarPlaySceneDelegate`):**
  - Driver-safe CarPlay tabs for **EQ Presets & Quick Controls (Bypass / A-B / Pink Noise)**, **Library**, and **Now Playing** quick buttons
- **AUv3 Audio Unit Extension (`AirEQProAU`):**
  - Zero-allocation real-time `RealtimeDSPProcessor` with full `AUParameterTree` automation and App Group preset sync

---

## Building & Running on Your iPhone Air

Because native iOS apps require Apple's Xcode toolchain on macOS (or cloud macOS runners):

### Option 1: Build & Install from Windows (No Mac Required)
Run the included PowerShell script [install-from-windows.ps1](install-from-windows.ps1):
```powershell
cd AirEQPro
.\install-from-windows.ps1
```
This script pushes `AirEQPro` to GitHub, builds an unsigned `AirEQPro.ipa` on GitHub Actions' free `macos-15` runner (`.github/workflows/ios-build.yml`), downloads `AirEQPro/dist/AirEQPro.ipa` to your PC, and opens it for **Sideloadly** (`https://sideloadly.io`) or **AltStore** (`https://altstore.io`) to install directly onto your iPhone Air over USB-C.

### Option 2: Build on a Mac with Xcode + XcodeGen
```bash
brew install xcodegen
cd AirEQPro
xcodegen generate
open AirEQPro.xcodeproj
```
1. Select the `AirEQPro` target -> **Signing & Capabilities** -> pick your Apple Developer Team.
2. *(Free Personal Team note)*: If you are using a free Apple ID (not a paid \$99 Apple Developer account), remove `com.apple.developer.carplay-audio` and `com.apple.security.application-groups` from `AirEQPro/Resources/AirEQPro.entitlements` and `AirEQProAU/AirEQProAU.entitlements`. The app automatically falls back to `UserDefaults.standard` and runs immediately on your iPhone Air!
3. To test **CarPlay** without a paid CarPlay entitlement, run on any iOS Simulator in Xcode and choose **I/O -> External Displays -> CarPlay**.
4. For real-car CarPlay dashboard display, request the free **CarPlay Audio App Entitlement** from Apple Developer Portal once enrolled.

---

## Project Layout

```text
AirEQPro/
├── project.yml                         # XcodeGen specification (App + AUv3 + Tests)
├── .github/workflows/ios-build.yml     # Automated macOS CI build & test workflow
├── Shared/
│   ├── Models/EQModels.swift           # Core EQ, Dynamics, Preset & Metering models
│   ├── DSP/
│   │   ├── BiquadMath.swift            # Exact RBJ biquads, transfer curves & log mapping
│   │   ├── SpectrumAndLUFSAnalyzer.swift # vDSP 2048-pt FFT + K-weighted LUFS metering
│   │   ├── RealtimeDSPProcessor.swift  # Zero-alloc stereo PEQ + Compressor + Limiter (AUv3)
│   │   └── TestSignalGenerator.swift   # Pink/White noise, Sine & 20-20k Log Sweep
│   ├── Presets/
│   │   ├── FactoryPresets.swift        # CarPlay cabin, studio & genre presets
│   │   ├── SpotifyEQTranslator.swift   # Analytic 6-band Spotify & 3-band Head-Unit mapper
│   │   └── EQStateStore.swift          # @Observable store, A/B, Undo/Redo, App Group sync
│   └── Utilities/HapticsManager.swift  # iPhone Air CoreHaptics & detent feedback
├── AirEQPro/
│   ├── App/                            # AppCoordinator & SwiftUI + CarPlay multi-scene App
│   ├── Audio/AirEQAudioEngine.swift    # AVAudioEngine chain, CarPlay routes & Remote Controls
│   ├── CarPlay/CarPlaySceneDelegate.swift # Native CarPlay CPTabBarTemplate UI
│   ├── Views/                          # Parametric Canvas, 10-Band Faders, Dynamics, CarPlay Tools
│   └── Resources/                      # Info.plist, Entitlements & Assets.xcassets
├── AirEQProAU/                         # Native AUv3 Audio Unit plugin + SwiftUI view controller
└── AirEQProTests/AirEQDSPTests.swift   # Unit tests for DSP math, limiter, translator & store
```
