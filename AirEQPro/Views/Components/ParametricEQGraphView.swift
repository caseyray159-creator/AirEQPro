import SwiftUI

/// Interactive 120Hz ProMotion Parametric EQ Canvas with real-time 60fps Pre/Post FFT Spectrum,
/// Peak Hold trace, exact RBJ composite curve, and draggable 10-band nodes with Taptic detents.
public struct ParametricEQGraphView: View {
    @Bindable var store: EQStateStore
    let meterSnapshot: AudioMeterSnapshot
    let sampleRate: Double

    @State private var activeDragBandIndex: Int?

    private let freqGridMarks: [(Float, String)] = [
        (30, "30"), (60, "60"), (125, "125"), (250, "250"), (500, "500"),
        (1000, "1k"), (2000, "2k"), (4000, "4k"), (8000, "8k"), (16000, "16k")
    ]
    private let gainGridMarks: [Float] = [18, 12, 6, 0, -6, -12, -18]

    public init(store: EQStateStore, meterSnapshot: AudioMeterSnapshot, sampleRate: Double = 48_000.0) {
        self.store = store
        self.meterSnapshot = meterSnapshot
        self.sampleRate = sampleRate
    }

    public var body: some View {
        GeometryReader { geo in
            let plotRect = CGRect(
                x: 28,
                y: 12,
                width: max(10, geo.size.width - 38),
                height: max(10, geo.size.height - 32)
            )

            ZStack(alignment: .topLeading) {
                // High-FPS Canvas: Grid + Live FFT Spectrum + Composite EQ Curve
                Canvas { context, _ in
                    drawGrid(in: &context, rect: plotRect)
                    if store.showPreEQSpectrum {
                        drawSpectrum(in: &context, rect: plotRect, values: meterSnapshot.spectrumPre, isPre: true)
                    }
                    drawSpectrum(in: &context, rect: plotRect, values: meterSnapshot.spectrumPost, isPre: false)
                    if store.showPeakHold {
                        drawPeakHold(in: &context, rect: plotRect, values: meterSnapshot.spectrumPeakHold)
                    }
                    drawSelectedBandFill(in: &context, rect: plotRect)
                    drawCompositeCurve(in: &context, rect: plotRect)
                }

                // Draggable 10-Band Parametric Nodes
                ForEach(store.configuration.bands) { band in
                    let point = nodePosition(for: band, in: plotRect)
                    let isSelected = (band.id == store.selectedBandIndex)
                    let color = band.isEnabled ? AirEQTheme.bandColor(band.id) : AirEQTheme.textMuted

                    ZStack {
                        if isSelected {
                            Circle()
                                .fill(color.opacity(0.24))
                                .frame(width: 38, height: 38)
                        }

                        Circle()
                            .fill(isSelected ? color : AirEQTheme.surfaceElevated)
                            .frame(width: isSelected ? 24 : 20, height: isSelected ? 24 : 20)
                            .overlay(
                                Circle()
                                    .stroke(color, lineWidth: isSelected ? 2.5 : 1.75)
                            )
                            .shadow(color: isSelected ? color.opacity(0.6) : .clear, radius: 8)

                        Text("\(band.id + 1)")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(isSelected ? Color.black : AirEQTheme.textPrimary)
                    }
                    .frame(width: 44, height: 44) // Generous iPhone Air touch target
                    .contentShape(Circle())
                    .position(point)
                    .opacity(store.configuration.isBypassed ? 0.35 : 1.0)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if activeDragBandIndex != band.id {
                                    activeDragBandIndex = band.id
                                    store.selectedBandIndex = band.id
                                    store.beginContinuousEdit()
                                    HapticsManager.shared.bandSelected()
                                }

                                let nx = Double((value.location.x - plotRect.minX) / plotRect.width)
                                let ny = Double((value.location.y - plotRect.minY) / plotRect.height)
                                let newFreq = EQCoordinateMath.normalizedXToFrequency(nx)
                                var newGain = EQCoordinateMath.normalizedYToGain(ny)

                                // Magnetic 0 dB center snap
                                if abs(newGain) < 0.35 {
                                    newGain = 0.0
                                }

                                HapticsManager.shared.gainDetentIfNeeded(for: newGain)
                                store.updateBand(index: band.id, frequency: newFreq, gain: newGain)
                            }
                            .onEnded { _ in
                                activeDragBandIndex = nil
                                store.endContinuousEdit()
                                HapticsManager.shared.resetDetentTracking()
                            }
                    )
                    .onTapGesture(count: 2) {
                        store.selectedBandIndex = band.id
                        store.updateBand(index: band.id, gain: 0.0, recordUndo: true)
                        HapticsManager.shared.toggleClick()
                    }
                }

                // Floating Live Telemetry HUD when dragging a node
                if let dragIdx = activeDragBandIndex,
                   store.configuration.bands.indices.contains(dragIdx) {
                    let band = store.configuration.bands[dragIdx]
                    HStack(spacing: 8) {
                        Circle()
                            .fill(AirEQTheme.bandColor(band.id))
                            .frame(width: 8, height: 8)
                        Text("B\(band.id + 1) \(band.filterType.shortLabel)")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                        Text(band.formattedFrequency)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(AirEQTheme.accentCyan)
                        Text(String(format: "%+.1f dB", band.gain))
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                        Text(String(format: "Q %.2f", band.q))
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(AirEQTheme.textSecondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(AirEQTheme.stroke, lineWidth: 1))
                    .position(x: geo.size.width * 0.5, y: 22)
                    .transition(.opacity)
                }

                // Bypass Watermark Banner
                if store.configuration.isBypassed {
                    Text("EQ BYPASSED")
                        .font(.system(size: 11, weight: .heavy, design: .monospaced))
                        .foregroundStyle(AirEQTheme.accentAmber)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(AirEQTheme.accentAmber.opacity(0.15), in: Capsule())
                        .position(x: geo.size.width - 68, y: 22)
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.045, green: 0.058, blue: 0.095), AirEQTheme.background],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(AirEQTheme.stroke, lineWidth: 1)
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Canvas Drawing Helpers

    private func nodePosition(for band: EQBand, in rect: CGRect) -> CGPoint {
        let nx = EQCoordinateMath.frequencyToNormalizedX(band.frequency)
        let visualGain: Float = (band.filterType == .lowPass || band.filterType == .highPass) ? 0.0 : band.gain
        let ny = EQCoordinateMath.gainToNormalizedY(visualGain)
        return CGPoint(
            x: rect.minX + CGFloat(nx) * rect.width,
            y: rect.minY + CGFloat(ny) * rect.height
        )
    }

    private func drawGrid(in context: inout GraphicsContext, rect: CGRect) {
        // Horizontal Gain Lines
        for db in gainGridMarks {
            let ny = EQCoordinateMath.gainToNormalizedY(db)
            let y = rect.minY + CGFloat(ny) * rect.height
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: y))
            path.addLine(to: CGPoint(x: rect.maxX, y: y))
            let isZero = (db == 0)
            context.stroke(
                path,
                with: .color(isZero ? Color.white.opacity(0.24) : AirEQTheme.gridLine),
                lineWidth: isZero ? 1.2 : 0.75
            )

            let label = Text(db > 0 ? "+\(Int(db))" : "\(Int(db))")
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(isZero ? AirEQTheme.textSecondary : AirEQTheme.textMuted)
            context.draw(label, at: CGPoint(x: rect.minX - 14, y: y))
        }

        // Vertical Frequency Lines
        for (freq, title) in freqGridMarks {
            let nx = EQCoordinateMath.frequencyToNormalizedX(freq)
            let x = rect.minX + CGFloat(nx) * rect.width
            var path = Path()
            path.move(to: CGPoint(x: x, y: rect.minY))
            path.addLine(to: CGPoint(x: x, y: rect.maxY))
            context.stroke(path, with: .color(AirEQTheme.gridLine), lineWidth: 0.75)

            let label = Text(title)
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(AirEQTheme.textMuted)
            context.draw(label, at: CGPoint(x: x, y: rect.maxY + 11))
        }
    }

    private func drawSpectrum(in context: inout GraphicsContext, rect: CGRect, values: [Float], isPre: Bool) {
        guard values.count > 1 else { return }

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))

        for i in 0..<values.count {
            let nx = Double(i) / Double(values.count - 1)
            let x = rect.minX + CGFloat(nx) * rect.width
            let amp = CGFloat(min(max(values[i], 0), 1))
            let y = rect.maxY - amp * rect.height
            path.addLine(to: CGPoint(x: x, y: y))
        }

        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()

        if isPre {
            context.fill(path, with: .color(Color.white.opacity(0.05)))
        } else {
            let gradient = Gradient(colors: [
                AirEQTheme.accentCyan.opacity(0.32),
                AirEQTheme.accentIndigo.opacity(0.18),
                AirEQTheme.accentIndigo.opacity(0.02)
            ])
            context.fill(
                path,
                with: .linearGradient(gradient, startPoint: CGPoint(x: 0, y: rect.minY), endPoint: CGPoint(x: 0, y: rect.maxY))
            )
        }
    }

    private func drawPeakHold(in context: inout GraphicsContext, rect: CGRect, values: [Float]) {
        guard values.count > 1 else { return }
        var path = Path()
        for i in 0..<values.count {
            let nx = Double(i) / Double(values.count - 1)
            let x = rect.minX + CGFloat(nx) * rect.width
            let y = rect.maxY - CGFloat(min(max(values[i], 0), 1)) * rect.height
            if i == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        context.stroke(path, with: .color(AirEQTheme.accentCyan.opacity(0.35)), lineWidth: 1.0)
    }

    private func drawSelectedBandFill(in context: inout GraphicsContext, rect: CGRect) {
        guard store.configuration.bands.indices.contains(store.selectedBandIndex) else { return }
        let band = store.configuration.bands[store.selectedBandIndex]
        guard band.isEnabled, !store.configuration.isBypassed else { return }

        let coeffs = BiquadCoefficients.make(for: band, sampleRate: sampleRate)
        let zeroY = rect.minY + CGFloat(EQCoordinateMath.gainToNormalizedY(0)) * rect.height

        var fillPath = Path()
        fillPath.move(to: CGPoint(x: rect.minX, y: zeroY))
        let steps = 120
        for i in 0..<steps {
            let nx = Double(i) / Double(steps - 1)
            let freq = Double(EQCoordinateMath.normalizedXToFrequency(nx))
            let db = coeffs.magnitudeDB(at: freq, sampleRate: sampleRate)
            let x = rect.minX + CGFloat(nx) * rect.width
            let y = rect.minY + CGFloat(EQCoordinateMath.gainToNormalizedY(Float(db))) * rect.height
            fillPath.addLine(to: CGPoint(x: x, y: y))
        }
        fillPath.addLine(to: CGPoint(x: rect.maxX, y: zeroY))
        fillPath.closeSubpath()

        let color = AirEQTheme.bandColor(band.id)
        context.fill(fillPath, with: .color(color.opacity(0.14)))
    }

    private func drawCompositeCurve(in context: inout GraphicsContext, rect: CGRect) {
        let samples = EQCoordinateMath.sampleCompositeCurve(
            bands: store.configuration.bands,
            pointCount: 160,
            sampleRate: sampleRate
        )
        guard !samples.isEmpty else { return }

        let zeroY = rect.minY + CGFloat(EQCoordinateMath.gainToNormalizedY(0)) * rect.height
        var strokePath = Path()
        var fillPath = Path()
        fillPath.move(to: CGPoint(x: rect.minX, y: zeroY))

        for (idx, pt) in samples.enumerated() {
            let x = rect.minX + CGFloat(pt.x) * rect.width
            let y = rect.minY + CGFloat(EQCoordinateMath.gainToNormalizedY(Float(pt.gainDB))) * rect.height
            let cgPoint = CGPoint(x: x, y: y)
            if idx == 0 {
                strokePath.move(to: cgPoint)
            } else {
                strokePath.addLine(to: cgPoint)
            }
            fillPath.addLine(to: cgPoint)
        }

        fillPath.addLine(to: CGPoint(x: rect.maxX, y: zeroY))
        fillPath.closeSubpath()

        let curveColor = store.configuration.isBypassed ? AirEQTheme.textMuted : AirEQTheme.accentCyan
        context.fill(fillPath, with: .color(curveColor.opacity(0.08)))
        context.stroke(
            strokePath,
            with: .color(curveColor.opacity(0.35)),
            style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round)
        )
        context.stroke(
            strokePath,
            with: .color(curveColor),
            style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
        )
    }
}
