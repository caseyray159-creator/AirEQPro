import Foundation

/// Audio-thread-safe calibration signal generator for CarPlay cabin tuning & EQ verification.
/// Generates Pink Noise (Paul Kellet's 7-stage filter), White Noise, Sine references, and 20Hz-20kHz Log Sweeps.
public final class TestSignalGenerator: @unchecked Sendable {
    private var mode: TestSignalMode = .off
    private var sampleRate: Double = 48_000.0
    private var phase: Double = 0.0
    private var sweepPosition: Double = 0.0
    private let sweepDurationSeconds: Double = 8.0
    private let gainLinear: Float = 0.22 // -13 dBFS safe calibration level

    // Paul Kellet pink noise state
    private var b0: Double = 0
    private var b1: Double = 0
    private var b2: Double = 0
    private var b3: Double = 0
    private var b4: Double = 0
    private var b5: Double = 0
    private var b6: Double = 0

    // Fast deterministic xorshift64* PRNG (no locks, audio-thread safe)
    private var rngState: UInt64 = 0x8A5CD789635D2DFF

    public init(sampleRate: Double = 48_000.0) {
        self.sampleRate = sampleRate
    }

    public func setMode(_ newMode: TestSignalMode) {
        mode = newMode
        if newMode == .logSweep {
            sweepPosition = 0
        }
    }

    public func setSampleRate(_ newRate: Double) {
        if newRate > 0 { sampleRate = newRate }
    }

    @inline(__always)
    public func nextSample() -> Float {
        switch mode {
        case .off:
            return 0.0

        case .whiteNoise:
            return Float(nextWhiteNoise()) * gainLinear

        case .pinkNoise:
            let white = nextWhiteNoise()
            b0 = 0.99886 * b0 + white * 0.0555179
            b1 = 0.99332 * b1 + white * 0.0750759
            b2 = 0.96900 * b2 + white * 0.1538520
            b3 = 0.86650 * b3 + white * 0.3104856
            b4 = 0.55000 * b4 + white * 0.5329522
            b5 = -0.7616 * b5 - white * 0.0168980
            let pink = b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362
            b6 = white * 0.115926
            return Float(pink * 0.11) * gainLinear

        case .sine60Hz:
            return nextSine(frequency: 60.0) * gainLinear

        case .sine1kHz:
            return nextSine(frequency: 1_000.0) * gainLinear

        case .logSweep:
            let t = sweepPosition / sweepDurationSeconds
            let fStart = 20.0
            let fEnd = 20_000.0
            let freq = fStart * pow(fEnd / fStart, t)
            sweepPosition += 1.0 / sampleRate
            if sweepPosition >= sweepDurationSeconds {
                sweepPosition = 0.0
            }
            return nextSine(frequency: freq) * gainLinear
        }
    }

    @inline(__always)
    private func nextSine(frequency: Double) -> Float {
        let out = sin(phase)
        phase += (2.0 * Double.pi * frequency) / sampleRate
        if phase >= 2.0 * Double.pi {
            phase -= 2.0 * Double.pi
        }
        return Float(out)
    }

    @inline(__always)
    private func nextWhiteNoise() -> Double {
        rngState ^= rngState >> 12
        rngState ^= rngState << 25
        rngState ^= rngState >> 27
        let val = rngState &* 2685821657736338717
        // Map to [-1.0, 1.0]
        return (Double(val >> 11) * (1.0 / 9007199254740992.0)) * 2.0 - 1.0
    }
}
