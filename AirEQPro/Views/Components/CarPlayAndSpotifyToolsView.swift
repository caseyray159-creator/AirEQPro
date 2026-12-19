import SwiftUI
import UIKit

/// Dedicated CarPlay Cabin Calibration & Spotify 6-Band Curve Translator tab.
/// Translates the active 10-band Parametric/Graphic EQ curve into Spotify iOS's 6-band EQ
/// and a 3-band Car Head-Unit tone guide, plus provides real-time cabin test signals.
public struct CarPlayAndSpotifyToolsView: View {
    @Bindable var store: EQStateStore
    let audioEngine: AirEQAudioEngine

    @State private var copiedBanner = false

    public init(store: EQStateStore, audioEngine: AirEQAudioEngine) {
        self.store = store
        self.audioEngine = audioEngine
    }

    public var body: some View {
        let spotifyBands = SpotifyEQTranslator.translateToSpotify6Band(
            configuration: store.configuration,
            sampleRate: audioEngine.sampleRateHz
        )
        let headUnit = SpotifyEQTranslator.translateToCarHeadUnit(
            configuration: store.configuration,
            sampleRate: audioEngine.sampleRateHz
        )

        ScrollView(showsIndicators: false) {
            VStack(spacing: 12) {
                routeStatusCard
                spotifyTranslatorCard(bands: spotifyBands, headUnit: headUnit)
                calibrationSignalCard
                iosSandboxGuideCard
            }
            .padding(.bottom, 8)
        }
    }

    // MARK: - Live Output Route & CarPlay Telemetry

    private var routeStatusCard: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill((audioEngine.isCarPlayAudioConnected ? AirEQTheme.accentGreen : AirEQTheme.accentCyan).opacity(0.16))
                    .frame(width: 42, height: 42)
                Image(systemName: audioEngine.isCarPlayAudioConnected ? "car.fill" : "hifispeaker.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(audioEngine.isCarPlayAudioConnected ? AirEQTheme.accentGreen : AirEQTheme.accentCyan)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(audioEngine.isCarPlayAudioConnected ? "CARPLAY AUDIO ACTIVE" : "ACTIVE OUTPUT ROUTE")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(audioEngine.isCarPlayAudioConnected ? AirEQTheme.accentGreen : AirEQTheme.textMuted)
                Text(audioEngine.activeOutputRouteName)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(AirEQTheme.textPrimary)
                Text(String(format: "%.1f kHz • 32-bit Float DSP Engine", audioEngine.sampleRateHz / 1000.0))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(AirEQTheme.textSecondary)
            }
            Spacer()
        }
        .studioCard()
    }

    // MARK: - Spotify 6-Band & Head-Unit Translator

    private func spotifyTranslatorCard(
        bands: [TranslatedEQBand],
        headUnit: CarHeadUnitToneTranslation
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Label("SPOTIFY 6-BAND CURVE TRANSLATOR", systemImage: "dot.radiowaves.left.and.right")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(AirEQTheme.accentGreen)
                    Text("Live equivalent for Spotify iOS -> Settings -> Playback -> Equalizer")
                        .font(.system(size: 11))
                        .foregroundStyle(AirEQTheme.textSecondary)
                }
                Spacer()
                Button {
                    let text = SpotifyEQTranslator.formattedSummary(
                        presetName: store.activePresetName,
                        configuration: store.configuration
                    )
                    UIPasteboard.general.string = text
                    HapticsManager.shared.presetApplied()
                    withAnimation { copiedBanner = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                        withAnimation { copiedBanner = false }
                    }
                } label: {
                    Label(copiedBanner ? "Copied" : "Copy", systemImage: copiedBanner ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(AirEQTheme.accentGreen, in: Capsule())
                }
            }

            // Visual 6-band Spotify slider mirror
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(bands) { band in
                    VStack(spacing: 4) {
                        Text(band.formattedDB)
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(band.gainDB >= 0 ? AirEQTheme.accentGreen : AirEQTheme.accentAmber)

                        GeometryReader { geo in
                            let h = geo.size.height
                            let midY = h * 0.5
                            let knobY = h * (1.0 - CGFloat(band.normalizedSlider))

                            ZStack {
                                Capsule()
                                    .fill(Color.white.opacity(0.08))
                                    .frame(width: 5)
                                Rectangle()
                                    .fill(Color.white.opacity(0.25))
                                    .frame(width: 14, height: 1)
                                    .position(x: geo.size.width * 0.5, y: midY)
                                Circle()
                                    .fill(AirEQTheme.accentGreen)
                                    .frame(width: 12, height: 12)
                                    .position(x: geo.size.width * 0.5, y: min(max(6, knobY), h - 6))
                            }
                        }
                        .frame(height: 86)

                        Text(band.label)
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundStyle(AirEQTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(10)
            .background(AirEQTheme.background, in: RoundedRectangle(cornerRadius: 12))

            // 3-Band Car Head-Unit Tone Equivalent
            HStack(spacing: 8) {
                toneBadge(title: "HEAD UNIT BASS", steps: headUnit.bassSteps, db: headUnit.bassDB)
                toneBadge(title: "MID", steps: headUnit.midSteps, db: headUnit.midDB)
                toneBadge(title: "TREBLE", steps: headUnit.trebleSteps, db: headUnit.trebleDB)
            }
        }
        .studioCard()
    }

    private func toneBadge(title: String, steps: Int, db: Double) -> some View {
        VStack(spacing: 3) {
            Text(title)
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(AirEQTheme.textMuted)
            Text(steps >= 0 ? "+\(steps)" : "\(steps)")
                .font(.system(size: 16, weight: .heavy, design: .monospaced))
                .foregroundStyle(AirEQTheme.accentCyan)
            Text(String(format: "%+.1f dB", db))
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(AirEQTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(AirEQTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Car Cabin Calibration Signal Generator

    private var calibrationSignalCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("CABIN ACOUSTIC TEST SIGNALS", systemImage: "waveform.badge.magnifyingglass")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(AirEQTheme.accentAmber)

            Text("Play calibration noise or sweeps over CarPlay through the live EQ to find door panel rattles (60-250 Hz) and dial in your cabin curve.")
                .font(.system(size: 11))
                .foregroundStyle(AirEQTheme.textSecondary)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                ForEach(TestSignalMode.allCases) { mode in
                    let active = audioEngine.testSignalMode == mode
                    Button {
                        audioEngine.setTestSignal(mode)
                        HapticsManager.shared.toggleClick()
                    } label: {
                        Text(mode.rawValue)
                            .font(.system(size: 11, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .foregroundStyle(active ? .black : AirEQTheme.textPrimary)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(active ? AirEQTheme.accentAmber : AirEQTheme.surfaceElevated)
                            )
                    }
                }
            }
        }
        .studioCard()
    }

    // MARK: - Transparent iOS Audio Sandbox & Spotify Guidance

    private var iosSandboxGuideCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("ABOUT SPOTIFY + CARPLAY ON iOS", systemImage: "info.circle.fill")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(AirEQTheme.accentCyan)

            Text("iOS sandboxes every app's audio stream, so Apple does not allow any third-party app to intercept or apply real-time EQ directly onto Spotify's DRM stream.")
                .font(.system(size: 11))
                .foregroundStyle(AirEQTheme.textSecondary)

            VStack(alignment: .leading, spacing: 6) {
                guideStep("1", "Full Pro EQ in CarPlay: Import FLAC/WAV/MP3 tracks into AirEQ Pro and control presets directly from your CarPlay screen.")
                guideStep("2", "Tune for Spotify: Sculpt your car sound here using Pink Noise or local tracks, then copy the translated 6-band values into Spotify's built-in EQ.")
                guideStep("3", "Hardware System-Wide PEQ: For live 10-band Parametric EQ on Spotify over AUX/Bluetooth, pair a pocket DSP DAC (e.g., Qudelix-5K) with your iPhone Air.")
            }
        }
        .studioCard()
    }

    private func guideStep(_ num: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(num)
                .font(.system(size: 10, weight: .heavy, design: .monospaced))
                .foregroundStyle(.black)
                .frame(width: 18, height: 18)
                .background(AirEQTheme.accentCyan, in: Circle())
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(AirEQTheme.textPrimary.opacity(0.9))
        }
    }
}
