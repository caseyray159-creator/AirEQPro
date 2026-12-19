import SwiftUI

/// Tactile 10-Band ISO Graphic EQ vertical fader bank with iPhone Air Taptic detents
/// at 0 dB and ±3 / ±6 / ±12 dB marks. Double-tap any fader to snap cleanly to 0 dB.
public struct GraphicEQDeckView: View {
    @Bindable var store: EQStateStore

    public init(store: EQStateStore) {
        self.store = store
    }

    public var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("10-BAND GRAPHIC EQ")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(AirEQTheme.textSecondary)
                Spacer()
                Button {
                    store.flattenAllBands()
                } label: {
                    Label("Flat", systemImage: "line.3.horizontal")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AirEQTheme.accentCyan)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(AirEQTheme.accentCyan.opacity(0.14), in: Capsule())
                }
            }

            HStack(spacing: 4) {
                ForEach(store.configuration.bands) { band in
                    VerticalEQFader(
                        label: EQBand.isoLabels[band.id],
                        gainDB: band.gain,
                        color: band.isEnabled ? AirEQTheme.bandColor(band.id) : AirEQTheme.textMuted,
                        isEnabled: band.isEnabled && !store.configuration.isBypassed,
                        onBeginDrag: {
                            store.selectedBandIndex = band.id
                            store.beginContinuousEdit()
                            HapticsManager.shared.bandSelected()
                        },
                        onChange: { newGain in
                            var snapped = newGain
                            if abs(snapped) < 0.35 { snapped = 0.0 }
                            HapticsManager.shared.gainDetentIfNeeded(for: snapped)
                            store.updateBand(index: band.id, gain: snapped)
                        },
                        onEndDrag: {
                            store.endContinuousEdit()
                            HapticsManager.shared.resetDetentTracking()
                        },
                        onDoubleTap: {
                            store.updateBand(index: band.id, gain: 0.0, recordUndo: true)
                            HapticsManager.shared.toggleClick()
                        }
                    )
                }
            }
            .frame(maxHeight: .infinity)

            // Quick Preamp Strip
            HStack(spacing: 10) {
                Text("PREAMP")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(AirEQTheme.textMuted)
                Slider(
                    value: Binding(
                        get: { Double(store.configuration.preampDB) },
                        set: { val in
                            var snapped = Float(val)
                            if abs(snapped) < 0.3 { snapped = 0 }
                            HapticsManager.shared.gainDetentIfNeeded(for: snapped)
                            store.configuration.preampDB = snapped
                        }
                    ),
                    in: -18...18
                ) { editing in
                    if editing { store.beginContinuousEdit() }
                    else {
                        store.endContinuousEdit()
                        HapticsManager.shared.resetDetentTracking()
                    }
                }
                .tint(AirEQTheme.accentCyan)

                Text(String(format: "%+.1f dB", store.configuration.preampDB))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(AirEQTheme.textPrimary)
                    .frame(width: 60, alignment: .trailing)
            }
            .padding(.top, 4)
        }
        .studioCard(cornerRadius: 16, padding: 12)
    }
}

private struct VerticalEQFader: View {
    let label: String
    let gainDB: Float
    let color: Color
    let isEnabled: Bool
    let onBeginDrag: () -> Void
    let onChange: (Float) -> Void
    let onEndDrag: () -> Void
    let onDoubleTap: () -> Void

    @State private var isDragging = false

    var body: some View {
        VStack(spacing: 6) {
            Text(gainDB >= 0 ? String(format: "+%.0f", gainDB) : String(format: "%.0f", gainDB))
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(abs(gainDB) < 0.25 ? AirEQTheme.textMuted : color)
                .frame(height: 12)

            GeometryReader { geo in
                let h = max(1, geo.size.height)
                let midY = h * 0.5
                let norm = CGFloat(EQCoordinateMath.gainToNormalizedY(gainDB))
                let thumbY = norm * h
                let fillTop = min(midY, thumbY)
                let fillHeight = abs(thumbY - midY)

                ZStack {
                    // Track rail
                    Capsule()
                        .fill(Color.white.opacity(0.08))
                        .frame(width: 6)

                    // Center 0 dB detent tick
                    Rectangle()
                        .fill(Color.white.opacity(0.28))
                        .frame(width: 14, height: 1.2)
                        .position(x: geo.size.width * 0.5, y: midY)

                    // Active fill from 0 dB center
                    Capsule()
                        .fill(color.opacity(isEnabled ? 0.85 : 0.25))
                        .frame(width: 6, height: max(2, fillHeight))
                        .position(x: geo.size.width * 0.5, y: fillTop + fillHeight * 0.5)

                    // Fader cap
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isDragging ? color : AirEQTheme.surfaceElevated)
                        .frame(width: 24, height: 14)
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .stroke(color, lineWidth: isDragging ? 2 : 1.4)
                        )
                        .shadow(color: isDragging ? color.opacity(0.6) : .clear, radius: 6)
                        .position(x: geo.size.width * 0.5, y: min(max(7, thumbY), h - 7))
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if !isDragging {
                                isDragging = true
                                onBeginDrag()
                            }
                            let ny = Double(value.location.y / h)
                            onChange(EQCoordinateMath.normalizedYToGain(ny))
                        }
                        .onEnded { _ in
                            isDragging = false
                            onEndDrag()
                        }
                )
                .onTapGesture(count: 2) {
                    onDoubleTap()
                }
            }

            Text(label)
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(AirEQTheme.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}
