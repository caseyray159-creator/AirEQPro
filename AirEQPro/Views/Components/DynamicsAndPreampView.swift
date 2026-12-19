import SwiftUI

/// Preamp Gain Staging, Auto-Gain Compensation, Soft-Knee Dynamics Compressor (with live transfer curve),
/// and True-Peak Brickwall Limiter for clean CarPlay head-unit headroom.
public struct DynamicsAndPreampView: View {
    @Bindable var store: EQStateStore
    let meterSnapshot: AudioMeterSnapshot

    public init(store: EQStateStore, meterSnapshot: AudioMeterSnapshot) {
        self.store = store
        self.meterSnapshot = meterSnapshot
    }

    public var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 12) {
                preampCard
                compressorCard
                limiterCard
            }
            .padding(.bottom, 8)
        }
    }

    // MARK: - Preamp & Auto-Gain

    private var preampCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("PREAMP & GAIN STAGING", systemImage: "dial.medium.fill")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(AirEQTheme.accentCyan)
                Spacer()
                Toggle("Auto-Gain", isOn: $store.configuration.autoGainEnabled)
                    .labelsHidden()
                    .tint(AirEQTheme.accentCyan)
                Text("Auto-Gain")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AirEQTheme.textSecondary)
            }

            controlRow(
                title: "Input Preamp",
                valueText: String(format: "%+.1f dB", store.configuration.preampDB),
                value: Binding(
                    get: { Double(store.configuration.preampDB) },
                    set: { store.configuration.preampDB = Float($0) }
                ),
                range: -18...18,
                tint: AirEQTheme.accentCyan
            )

            HStack {
                Text("Auto-Gain Trim:")
                    .font(.system(size: 11))
                    .foregroundStyle(AirEQTheme.textMuted)
                Text(String(format: "%+.1f dB", store.configuration.estimatedAutoGainOffsetDB))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(AirEQTheme.accentAmber)
                Spacer()
                Text("Effective Preamp:")
                    .font(.system(size: 11))
                    .foregroundStyle(AirEQTheme.textMuted)
                Text(String(format: "%+.1f dB", store.configuration.effectivePreampDB))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(AirEQTheme.textPrimary)
            }
        }
        .studioCard()
    }

    // MARK: - Dynamics Compressor

    private var compressorCard: some View {
        let dyn = store.configuration.dynamics

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("DYNAMICS COMPRESSOR", systemImage: "waveform.and.magnifyingglass")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(AirEQTheme.accentIndigo)
                Spacer()
                Text(String(format: "GR -%.1f dB", meterSnapshot.gainReductionDB))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(meterSnapshot.gainReductionDB > 0.5 ? AirEQTheme.accentAmber : AirEQTheme.textMuted)
                Toggle("", isOn: $store.configuration.dynamics.isCompressorEnabled)
                    .labelsHidden()
                    .tint(AirEQTheme.accentIndigo)
            }

            HStack(spacing: 12) {
                // Interactive Transfer Curve Canvas
                CompressorTransferCurveView(dynamics: dyn)
                    .frame(width: 112, height: 112)

                VStack(spacing: 8) {
                    controlRow(
                        title: "Threshold",
                        valueText: String(format: "%.1f dB", dyn.thresholdDB),
                        value: Binding(
                            get: { Double(store.configuration.dynamics.thresholdDB) },
                            set: { store.configuration.dynamics.thresholdDB = Float($0) }
                        ),
                        range: -40...0,
                        tint: AirEQTheme.accentIndigo
                    )
                    controlRow(
                        title: "Ratio",
                        valueText: String(format: "%.1f : 1", dyn.ratio),
                        value: Binding(
                            get: { Double(store.configuration.dynamics.ratio) },
                            set: { store.configuration.dynamics.ratio = Float($0) }
                        ),
                        range: 1.0...20.0,
                        tint: AirEQTheme.accentIndigo
                    )
                    controlRow(
                        title: "Makeup",
                        valueText: String(format: "+%.1f dB", dyn.makeupGainDB),
                        value: Binding(
                            get: { Double(store.configuration.dynamics.makeupGainDB) },
                            set: { store.configuration.dynamics.makeupGainDB = Float($0) }
                        ),
                        range: 0...18,
                        tint: AirEQTheme.accentIndigo
                    )
                }
            }

            HStack(spacing: 10) {
                controlRow(
                    title: "Attack",
                    valueText: String(format: "%.1f ms", dyn.attackMs),
                    value: Binding(
                        get: { Double(store.configuration.dynamics.attackMs) },
                        set: { store.configuration.dynamics.attackMs = Float($0) }
                    ),
                    range: 0.5...150,
                    tint: AirEQTheme.accentIndigo
                )
                controlRow(
                    title: "Release",
                    valueText: String(format: "%.0f ms", dyn.releaseMs),
                    value: Binding(
                        get: { Double(store.configuration.dynamics.releaseMs) },
                        set: { store.configuration.dynamics.releaseMs = Float($0) }
                    ),
                    range: 15...800,
                    tint: AirEQTheme.accentIndigo
                )
            }
        }
        .opacity(dyn.isCompressorEnabled ? 1.0 : 0.55)
        .studioCard()
    }

    // MARK: - True-Peak Limiter

    private var limiterCard: some View {
        let dyn = store.configuration.dynamics

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("TRUE-PEAK LIMITER (CARPLAY SAFE)", systemImage: "shield.lefthalf.filled")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(AirEQTheme.accentGreen)
                Spacer()
                Toggle("", isOn: $store.configuration.dynamics.isLimiterEnabled)
                    .labelsHidden()
                    .tint(AirEQTheme.accentGreen)
            }

            Text("Prevents digital clipping and distortion on factory CarPlay head units when bass or EQ bands are boosted.")
                .font(.system(size: 11))
                .foregroundStyle(AirEQTheme.textSecondary)

            HStack(spacing: 10) {
                controlRow(
                    title: "Ceiling",
                    valueText: String(format: "%.1f dBTP", dyn.limiterCeilingDB),
                    value: Binding(
                        get: { Double(store.configuration.dynamics.limiterCeilingDB) },
                        set: { store.configuration.dynamics.limiterCeilingDB = Float($0) }
                    ),
                    range: -6.0...(-0.1),
                    tint: AirEQTheme.accentGreen
                )
                controlRow(
                    title: "Release",
                    valueText: String(format: "%.0f ms", dyn.limiterReleaseMs),
                    value: Binding(
                        get: { Double(store.configuration.dynamics.limiterReleaseMs) },
                        set: { store.configuration.dynamics.limiterReleaseMs = Float($0) }
                    ),
                    range: 5...200,
                    tint: AirEQTheme.accentGreen
                )
            }
        }
        .opacity(dyn.isLimiterEnabled ? 1.0 : 0.55)
        .studioCard()
    }

    private func controlRow(
        title: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(AirEQTheme.textSecondary)
                Spacer()
                Text(valueText)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(AirEQTheme.textPrimary)
            }
            Slider(value: value, in: range) { editing in
                if editing { store.beginContinuousEdit() }
                else { store.endContinuousEdit() }
            }
            .tint(tint)
        }
    }
}

/// Renders the live Input dB -> Output dB soft-knee compressor transfer curve.
private struct CompressorTransferCurveView: View {
    let dynamics: DynamicsSettings

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 8, dy: 8)
            // Grid frame
            context.stroke(Path(rect), with: .color(AirEQTheme.stroke), lineWidth: 1)

            // 1:1 Unity Reference Diagonal
            var unity = Path()
            unity.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            unity.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            context.stroke(unity, with: .color(Color.white.opacity(0.18)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

            // Transfer Curve (-60 ... 0 dB)
            var curve = Path()
            let steps = 60
            for i in 0...steps {
                let inDB = -60.0 + Double(i) * (60.0 / Double(steps))
                let outDB = compressedOutput(inDB: inDB)
                let x = rect.minX + CGFloat((inDB + 60.0) / 60.0) * rect.width
                let y = rect.maxY - CGFloat(min(max((outDB + 60.0) / 60.0, 0), 1)) * rect.height
                if i == 0 {
                    curve.move(to: CGPoint(x: x, y: y))
                } else {
                    curve.addLine(to: CGPoint(x: x, y: y))
                }
            }
            context.stroke(curve, with: .color(AirEQTheme.accentIndigo), lineWidth: 2.2)

            // Threshold Marker Dot
            let thX = rect.minX + CGFloat((Double(dynamics.thresholdDB) + 60.0) / 60.0) * rect.width
            let thY = rect.maxY - CGFloat((Double(dynamics.thresholdDB) + 60.0) / 60.0) * rect.height
            let dotRect = CGRect(x: thX - 3.5, y: thY - 3.5, width: 7, height: 7)
            context.fill(Path(ellipseIn: dotRect), with: .color(AirEQTheme.accentCyan))
        }
        .background(AirEQTheme.background, in: RoundedRectangle(cornerRadius: 10))
    }

    private func compressedOutput(inDB: Double) -> Double {
        let th = Double(dynamics.thresholdDB)
        let ratio = max(Double(dynamics.ratio), 1.0)
        let knee = max(Double(dynamics.kneeDB), 0.0)
        let overshoot = inDB - th

        let gr: Double
        if knee > 0.01 && abs(overshoot) <= knee * 0.5 {
            let x = overshoot + knee * 0.5
            gr = ((1.0 - 1.0 / ratio) * x * x) / (2.0 * knee)
        } else if overshoot > 0 {
            gr = overshoot * (1.0 - 1.0 / ratio)
        } else {
            gr = 0
        }
        return inDB - gr
    }
}
