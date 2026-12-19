import SwiftUI

/// Precision inspector strip directly beneath the Parametric EQ canvas for tuning
/// the selected band's Filter Type, Frequency, Gain, Q factor, and Enable state.
public struct BandInspectorBar: View {
    @Bindable var store: EQStateStore

    public init(store: EQStateStore) {
        self.store = store
    }

    public var body: some View {
        let band = store.selectedBand
        let bandColor = AirEQTheme.bandColor(band.id)

        VStack(spacing: 10) {
            // Row 1: Band Selector Strip (1...10)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(store.configuration.bands) { item in
                        let selected = item.id == store.selectedBandIndex
                        Button {
                            store.selectedBandIndex = item.id
                            HapticsManager.shared.bandSelected()
                        } label: {
                            VStack(spacing: 2) {
                                Text("\(item.id + 1)")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                Text(EQBand.isoLabels[item.id])
                                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                            }
                            .frame(width: 34, height: 34)
                            .foregroundStyle(selected ? .black : (item.isEnabled ? AirEQTheme.textPrimary : AirEQTheme.textMuted))
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(selected ? AirEQTheme.bandColor(item.id) : AirEQTheme.surfaceElevated)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(selected ? AirEQTheme.bandColor(item.id) : AirEQTheme.stroke, lineWidth: 1)
                            )
                        }
                    }
                }
            }

            // Row 2: Filter Type Picker + Enable + Reset
            HStack(spacing: 6) {
                ForEach(EQFilterType.allCases) { type in
                    let isActive = band.filterType == type
                    Button {
                        store.updateBand(index: band.id, filterType: type, recordUndo: true)
                        HapticsManager.shared.toggleClick()
                    } label: {
                        Text(type.shortLabel)
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .foregroundStyle(isActive ? .black : AirEQTheme.textSecondary)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(isActive ? bandColor : AirEQTheme.surfaceElevated)
                            )
                    }
                }

                Button {
                    store.updateBand(index: band.id, isEnabled: !band.isEnabled, recordUndo: true)
                    HapticsManager.shared.toggleClick()
                } label: {
                    Image(systemName: band.isEnabled ? "power.circle.fill" : "power.circle")
                        .font(.system(size: 17))
                        .foregroundStyle(band.isEnabled ? AirEQTheme.accentGreen : AirEQTheme.textMuted)
                        .frame(width: 34, height: 30)
                        .background(AirEQTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))
                }

                Button {
                    store.resetSelectedBand()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AirEQTheme.textSecondary)
                        .frame(width: 34, height: 30)
                        .background(AirEQTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))
                }
            }

            // Row 3: Fine Precision Sliders (FREQ / GAIN / Q)
            HStack(spacing: 10) {
                // Frequency (Logarithmic)
                parameterSlider(
                    title: "FREQ",
                    valueText: band.formattedFrequency,
                    accent: bandColor,
                    value: Binding(
                        get: { EQCoordinateMath.frequencyToNormalizedX(band.frequency) },
                        set: { nx in
                            let hz = EQCoordinateMath.normalizedXToFrequency(nx)
                            store.updateBand(index: band.id, frequency: hz)
                        }
                    ),
                    range: 0...1
                )

                // Gain (Disabled for HP/LP)
                let gainSupported = (band.filterType != .lowPass && band.filterType != .highPass)
                parameterSlider(
                    title: "GAIN",
                    valueText: gainSupported ? String(format: "%+.1f dB", band.gain) : "—",
                    accent: bandColor,
                    value: Binding(
                        get: { Double(band.gain) },
                        set: { db in
                            var snapped = Float(db)
                            if abs(snapped) < 0.25 { snapped = 0 }
                            HapticsManager.shared.gainDetentIfNeeded(for: snapped)
                            store.updateBand(index: band.id, gain: snapped)
                        }
                    ),
                    range: Double(EQBand.minGainDB)...Double(EQBand.maxGainDB)
                )
                .disabled(!gainSupported)
                .opacity(gainSupported ? 1.0 : 0.4)

                // Q Factor
                parameterSlider(
                    title: "Q",
                    valueText: String(format: "%.2f", band.q),
                    accent: bandColor,
                    value: Binding(
                        get: { Double(band.q) },
                        set: { newQ in
                            store.updateBand(index: band.id, q: Float(newQ))
                        }
                    ),
                    range: Double(EQBand.minQ)...Double(EQBand.maxQ)
                )
            }
        }
        .studioCard(cornerRadius: 16, padding: 12)
    }

    private func parameterSlider(
        title: String,
        valueText: String,
        accent: Color,
        value: Binding<Double>,
        range: ClosedRange<Double>
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(AirEQTheme.textMuted)
                Spacer()
                Text(valueText)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(AirEQTheme.textPrimary)
            }
            Slider(value: value, in: range) { editing in
                if editing {
                    store.beginContinuousEdit()
                } else {
                    store.endContinuousEdit()
                    HapticsManager.shared.resetDetentTracking()
                }
            }
            .tint(accent)
        }
    }
}
