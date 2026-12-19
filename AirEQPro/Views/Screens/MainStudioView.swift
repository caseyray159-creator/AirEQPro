import SwiftUI

/// Primary iPhone Air Pro Equalizer cockpit combining:
/// - Studio Header (CarPlay status, Preset Picker, Undo/Redo, A/B Compare + Copy, Bypass)
/// - Real-time Stereo dBFS + LUFS + Gain Reduction Metering Strip
/// - 4 Pro Workspaces: Parametric + FFT, 10-Band Graphic, Dynamics & Limiter, CarPlay & Spotify Tools
/// - Docked Local Audio Player Bar
public struct MainStudioView: View {
    @Bindable var store: EQStateStore
    let audioEngine: AirEQAudioEngine

    @State private var showPresetSheet = false

    public init(store: EQStateStore, audioEngine: AirEQAudioEngine) {
        self.store = store
        self.audioEngine = audioEngine
    }

    public var body: some View {
        ZStack {
            AirEQTheme.background.ignoresSafeArea()

            VStack(spacing: 10) {
                topStudioHeader
                actionToolbar
                StereoMeterAndLUFSBar(snapshot: audioEngine.meterSnapshot)
                modeSelectorBar
                activeDeck
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                MiniAudioPlayerBar(audioEngine: audioEngine)
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 8)
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showPresetSheet) {
            PresetManagerSheet(store: store)
                .presentationDetents([.medium, .large])
                .preferredColorScheme(.dark)
        }
    }

    // MARK: - Top Studio Header

    private var topStudioHeader: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("AIR EQ")
                        .font(.system(size: 17, weight: .black, design: .rounded))
                        .foregroundStyle(AirEQTheme.textPrimary)
                    Text("PRO")
                        .font(.system(size: 10, weight: .heavy, design: .monospaced))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(AirEQTheme.accentCyan, in: RoundedRectangle(cornerRadius: 4))
                }
                HStack(spacing: 5) {
                    Circle()
                        .fill(audioEngine.isCarPlayAudioConnected ? AirEQTheme.accentGreen : AirEQTheme.accentCyan)
                        .frame(width: 6, height: 6)
                    Text(audioEngine.isCarPlayAudioConnected ? "CarPlay Active" : audioEngine.activeOutputRouteName)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(AirEQTheme.textSecondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            // Active Preset Pill Button
            Button {
                showPresetSheet = true
                HapticsManager.shared.bandSelected()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "slider.horizontal.below.square.filled.and.square")
                        .font(.system(size: 11))
                    Text(store.activePresetName)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                }
                .foregroundStyle(AirEQTheme.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(AirEQTheme.surfaceElevated, in: Capsule())
                .overlay(Capsule().stroke(AirEQTheme.stroke, lineWidth: 1))
            }
        }
    }

    // MARK: - Pro Action Strip (Undo/Redo, A/B Compare, Spectrum Toggles, Master Bypass)

    private var actionToolbar: some View {
        HStack(spacing: 6) {
            // Undo / Redo
            HStack(spacing: 2) {
                Button { store.undo() } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 30, height: 28)
                }
                .disabled(!store.canUndo)
                .opacity(store.canUndo ? 1.0 : 0.35)

                Button { store.redo() } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 30, height: 28)
                }
                .disabled(!store.canRedo)
                .opacity(store.canRedo ? 1.0 : 0.35)
            }
            .foregroundStyle(AirEQTheme.textPrimary)
            .background(AirEQTheme.surface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(AirEQTheme.stroke, lineWidth: 1))

            // A / B Compare Switcher + Copy
            HStack(spacing: 2) {
                ForEach(ABSlot.allCases, id: \.self) { slot in
                    let isSelected = store.activeSlot == slot
                    Button {
                        store.selectSlot(slot)
                    } label: {
                        Text(slot.rawValue)
                            .font(.system(size: 11, weight: .heavy, design: .monospaced))
                            .frame(width: 28, height: 28)
                            .foregroundStyle(isSelected ? .black : AirEQTheme.textSecondary)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(isSelected ? AirEQTheme.accentCyan : Color.clear)
                            )
                    }
                }

                Button {
                    store.copyCurrentSlotToOther()
                } label: {
                    Text(store.activeSlot == .slotA ? "A→B" : "B→A")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(AirEQTheme.textSecondary)
                        .padding(.horizontal, 6)
                        .frame(height: 28)
                }
            }
            .padding(2)
            .background(AirEQTheme.surface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(AirEQTheme.stroke, lineWidth: 1))

            Spacer()

            // Pre-EQ Spectrum Trace Toggle
            Button {
                store.showPreEQSpectrum.toggle()
                HapticsManager.shared.bandSelected()
            } label: {
                Text("PRE")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(store.showPreEQSpectrum ? AirEQTheme.accentCyan : AirEQTheme.textMuted)
                    .padding(.horizontal, 7)
                    .frame(height: 28)
                    .background(AirEQTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(AirEQTheme.stroke, lineWidth: 1))
            }

            // Master Bypass
            Button {
                store.toggleBypass()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "power")
                        .font(.system(size: 11, weight: .bold))
                    Text(store.configuration.isBypassed ? "BYP" : "ON")
                        .font(.system(size: 10, weight: .heavy, design: .monospaced))
                }
                .foregroundStyle(store.configuration.isBypassed ? AirEQTheme.accentAmber : .black)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(store.configuration.isBypassed ? AirEQTheme.accentAmber.opacity(0.18) : AirEQTheme.accentGreen)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(store.configuration.isBypassed ? AirEQTheme.accentAmber : Color.clear, lineWidth: 1)
                )
            }
        }
    }

    // MARK: - Mode Selector

    private var modeSelectorBar: some View {
        HStack(spacing: 6) {
            ForEach(EQViewMode.allCases) { mode in
                let active = store.viewMode == mode
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        store.viewMode = mode
                    }
                    HapticsManager.shared.bandSelected()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: mode.symbolName)
                            .font(.system(size: 11, weight: .semibold))
                        Text(mode.rawValue)
                            .font(.system(size: 11, weight: .bold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .foregroundStyle(active ? .black : AirEQTheme.textSecondary)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(active ? AirEQTheme.accentCyan : AirEQTheme.surface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(active ? Color.clear : AirEQTheme.stroke, lineWidth: 1)
                    )
                }
            }
        }
    }

    // MARK: - Main Workspace Deck

    @ViewBuilder
    private var activeDeck: some View {
        switch store.viewMode {
        case .parametric:
            VStack(spacing: 10) {
                ParametricEQGraphView(
                    store: store,
                    meterSnapshot: audioEngine.meterSnapshot,
                    sampleRate: audioEngine.sampleRateHz
                )
                .frame(minHeight: 220, maxHeight: .infinity)

                BandInspectorBar(store: store)
            }

        case .graphic:
            GraphicEQDeckView(store: store)

        case .dynamics:
            DynamicsAndPreampView(
                store: store,
                meterSnapshot: audioEngine.meterSnapshot
            )

        case .carTools:
            CarPlayAndSpotifyToolsView(
                store: store,
                audioEngine: audioEngine
            )
        }
    }
}
