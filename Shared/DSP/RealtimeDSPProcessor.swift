import Foundation

/// Zero-allocation, audio-thread-safe stereo DSP processor:
/// Preamp -> 10-Band Cascaded RBJ Parametric EQ -> Soft-Knee Stereo Compressor -> True-Peak Brickwall Limiter.
/// Used natively inside the AUv3 Audio Unit (`AirEQProAU`) and directly verifiable via unit tests.
public final class RealtimeDSPProcessor: @unchecked Sendable {
    public private(set) var sampleRate: Double
    private var config: EQConfiguration

    private var filtersL: [BiquadFilterState]
    private var filtersR: [BiquadFilterState]

    // Smoothed linear preamp & bypass crossfade
    private var currentPreampLinear: Float = 1.0
    private var targetPreampLinear: Float = 1.0
    private var currentWetMix: Float = 1.0
    private var targetWetMix: Float = 1.0

    // Compressor envelope state
    private var compEnvelopeDB: Float = -90.0
    private var compAttackCoeff: Float = 0.0
    private var compReleaseCoeff: Float = 0.0

    // Limiter gain reduction state
    private var limiterGain: Float = 1.0
    private var limiterReleaseCoeff: Float = 0.0

    // Live metering readouts
    public private(set) var latestGainReductionDB: Float = 0.0

    public init(sampleRate: Double = 48_000.0, configuration: EQConfiguration = .flat) {
        self.sampleRate = sampleRate
        self.config = configuration
        self.filtersL = Array(repeating: BiquadFilterState(), count: 10)
        self.filtersR = Array(repeating: BiquadFilterState(), count: 10)
        applyConfiguration(configuration)
    }

    public func setSampleRate(_ newSampleRate: Double) {
        guard newSampleRate > 0 else { return }
        sampleRate = newSampleRate
        reset()
        applyConfiguration(config)
    }

    public func reset() {
        for i in 0..<filtersL.count {
            filtersL[i].reset()
            filtersR[i].reset()
        }
        compEnvelopeDB = -90.0
        limiterGain = 1.0
        latestGainReductionDB = 0.0
    }

    public func applyConfiguration(_ newConfig: EQConfiguration) {
        self.config = newConfig
        self.targetPreampLinear = powf(10.0, newConfig.effectivePreampDB / 20.0)
        self.targetWetMix = newConfig.isBypassed ? 0.0 : 1.0

        for i in 0..<min(newConfig.bands.count, filtersL.count) {
            let coeffs = BiquadCoefficients.make(for: newConfig.bands[i], sampleRate: sampleRate)
            filtersL[i].coeffs = coeffs
            filtersR[i].coeffs = coeffs
        }

        let dyn = newConfig.dynamics
        compAttackCoeff = timeConstantCoeff(ms: dyn.attackMs)
        compReleaseCoeff = timeConstantCoeff(ms: dyn.releaseMs)
        limiterReleaseCoeff = timeConstantCoeff(ms: dyn.limiterReleaseMs)
    }

    /// Processes stereo audio buffers in-place with zero heap allocations.
    public func process(
        left: UnsafeMutablePointer<Float>,
        right: UnsafeMutablePointer<Float>,
        frameCount: Int
    ) {
        let dyn = config.dynamics
        let makeupLinear = powf(10.0, dyn.makeupGainDB / 20.0)
        let ceilingLinear = powf(10.0, dyn.limiterCeilingDB / 20.0)
        let smoothAlpha: Float = 0.0025

        var maxGR: Float = 0.0

        for frame in 0..<frameCount {
            let dryL = left[frame]
            let dryR = right[frame]

            // Smooth parameter transitions to avoid clicks/zipper noise
            currentPreampLinear += (targetPreampLinear - currentPreampLinear) * smoothAlpha
            currentWetMix += (targetWetMix - currentWetMix) * smoothAlpha

            // 1. Input Preamp
            var sL = dryL * currentPreampLinear
            var sR = dryR * currentPreampLinear

            // 2. 10-Band Cascaded Parametric EQ
            for i in 0..<10 {
                sL = filtersL[i].process(sL)
                sR = filtersR[i].process(sR)
            }

            // 3. Soft-Knee Stereo-Linked Compressor
            if dyn.isCompressorEnabled {
                let detector = max(abs(sL), abs(sR))
                let levelDB: Float = detector > 1e-6 ? 20.0 * log10f(detector) : -96.0

                if levelDB > compEnvelopeDB {
                    compEnvelopeDB = compAttackCoeff * compEnvelopeDB + (1.0 - compAttackCoeff) * levelDB
                } else {
                    compEnvelopeDB = compReleaseCoeff * compEnvelopeDB + (1.0 - compReleaseCoeff) * levelDB
                }

                let grDB = computeSoftKneeGainReduction(
                    inputDB: compEnvelopeDB,
                    thresholdDB: dyn.thresholdDB,
                    ratio: max(dyn.ratio, 1.0),
                    kneeDB: max(dyn.kneeDB, 0.0)
                )

                if grDB > maxGR { maxGR = grDB }

                let compGain = powf(10.0, -grDB / 20.0) * makeupLinear
                sL *= compGain
                sR *= compGain
            }

            // 4. Instant-Attack Brickwall Peak Limiter (Protects CarPlay head unit from clipping)
            if dyn.isLimiterEnabled {
                let peak = max(abs(sL), abs(sR))
                let desiredGain = peak > ceilingLinear ? (ceilingLinear / max(peak, 1e-9)) : 1.0
                if desiredGain < limiterGain {
                    limiterGain = desiredGain // Instant attack
                } else {
                    limiterGain = limiterReleaseCoeff * limiterGain + (1.0 - limiterReleaseCoeff) * desiredGain
                }
                if limiterGain < 1.0 {
                    let limGR = -20.0 * log10f(max(limiterGain, 1e-6))
                    if limGR > maxGR { maxGR = limGR }
                }
                sL *= limiterGain
                sR *= limiterGain
            }

            // 5. Glitch-free wet/dry bypass blend
            let dryMix = 1.0 - currentWetMix
            left[frame] = dryL * dryMix + sL * currentWetMix
            right[frame] = dryR * dryMix + sR * currentWetMix
        }

        latestGainReductionDB = maxGR
    }

    @inline(__always)
    private func computeSoftKneeGainReduction(
        inputDB: Float,
        thresholdDB: Float,
        ratio: Float,
        kneeDB: Float
    ) -> Float {
        let halfKnee = kneeDB * 0.5
        let overshoot = inputDB - thresholdDB

        if kneeDB > 0.001 && abs(overshoot) <= halfKnee {
            let x = overshoot + halfKnee
            return ((1.0 - 1.0 / ratio) * (x * x)) / (2.0 * kneeDB)
        } else if overshoot > 0 {
            return overshoot * (1.0 - 1.0 / ratio)
        }
        return 0.0
    }

    private func timeConstantCoeff(ms: Float) -> Float {
        let seconds = max(Double(ms) / 1000.0, 0.0001)
        return Float(exp(-1.0 / (seconds * sampleRate)))
    }
}
