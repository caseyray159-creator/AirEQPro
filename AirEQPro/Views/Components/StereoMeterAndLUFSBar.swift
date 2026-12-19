import SwiftUI

/// Pro studio stereo dBFS Peak/RMS bar meter, K-weighted LUFS telemetry (Momentary & Short-Term),
/// Gain Reduction bar, and Clip alert indicator.
public struct StereoMeterAndLUFSBar: View {
    let snapshot: AudioMeterSnapshot

    public init(snapshot: AudioMeterSnapshot) {
        self.snapshot = snapshot
    }

    public var body: some View {
        HStack(spacing: 10) {
            // Stereo L/R Peak & RMS Meters
            VStack(spacing: 4) {
                channelRow(label: "L", peakDB: snapshot.peakLeftDB, rmsDB: snapshot.rmsLeftDB)
                channelRow(label: "R", peakDB: snapshot.peakRightDB, rmsDB: snapshot.rmsRightDB)
            }
            .frame(maxWidth: .infinity)

            Divider()
                .frame(height: 28)
                .overlay(AirEQTheme.stroke)

            // LUFS Readout
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 4) {
                    Text("LUFS M")
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .foregroundStyle(AirEQTheme.textMuted)
                    Text(formatLUFS(snapshot.momentaryLUFS))
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(AirEQTheme.accentCyan)
                }
                HStack(spacing: 4) {
                    Text("SHORT")
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .foregroundStyle(AirEQTheme.textMuted)
                    Text(formatLUFS(snapshot.shortTermLUFS))
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(AirEQTheme.textSecondary)
                }
            }
            .frame(width: 78, alignment: .trailing)

            // Gain Reduction & Clip Badge
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 3) {
                    Text("GR")
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .foregroundStyle(AirEQTheme.textMuted)
                    Text(String(format: "-%.1f", snapshot.gainReductionDB))
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(snapshot.gainReductionDB > 0.5 ? AirEQTheme.accentAmber : AirEQTheme.textMuted)
                }
                Text(snapshot.isClipping ? "CLIP" : "SAFE")
                    .font(.system(size: 8, weight: .heavy, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .foregroundStyle(snapshot.isClipping ? .white : AirEQTheme.accentGreen)
                    .background(
                        Capsule().fill(snapshot.isClipping ? AirEQTheme.accentRed : AirEQTheme.accentGreen.opacity(0.16))
                    )
            }
            .frame(width: 48, alignment: .trailing)
        }
        .studioCard(cornerRadius: 12, padding: 8)
    }

    private func channelRow(label: String, peakDB: Float, rmsDB: Float) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(AirEQTheme.textMuted)
                .frame(width: 10)

            GeometryReader { geo in
                let peakFrac = normalizedMeter(peakDB)
                let rmsFrac = normalizedMeter(rmsDB)

                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.white.opacity(0.06))

                    RoundedRectangle(cornerRadius: 3)
                        .fill(
                            LinearGradient(
                                colors: [AirEQTheme.accentGreen, AirEQTheme.accentCyan, AirEQTheme.accentAmber, AirEQTheme.accentRed],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(0, geo.size.width * rmsFrac))

                    Rectangle()
                        .fill(peakDB > -1.0 ? AirEQTheme.accentRed : Color.white)
                        .frame(width: 2)
                        .offset(x: max(0, min(geo.size.width - 2, geo.size.width * peakFrac)))
                }
            }
            .frame(height: 8)

            Text(peakDB <= -59 ? "-∞" : String(format: "%.0f", peakDB))
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(peakDB > -1.0 ? AirEQTheme.accentRed : AirEQTheme.textSecondary)
                .frame(width: 24, alignment: .trailing)
        }
    }

    private func normalizedMeter(_ db: Float) -> CGFloat {
        let clamped = min(max(Double(db), -60.0), 0.0)
        return CGFloat((clamped + 60.0) / 60.0)
    }

    private func formatLUFS(_ value: Float) -> String {
        value <= -59.5 ? "-∞" : String(format: "%.1f", value)
    }
}
