import Foundation
import Accelerate
import AVFoundation

/// Real-time 2048-point Hann-windowed FFT spectrum analyzer and ITU-R BS.1770 K-weighted LUFS meter.
/// Designed to run cleanly inside an `AVAudioNode` audio tap without mutating UI state directly.
public final class SpectrumAndLUFSAnalyzer: @unchecked Sendable {
    public let fftSize: Int
    public let bandCount: Int
    private let log2n: vDSP_Length
    private let fftSetup: FFTSetup

    private var window: [Float]
    private var windowedBuffer: [Float]
    private var realPart: [Float]
    private var imagPart: [Float]
    private var magnitudes: [Float]

    private var smoothedPost: [Float]
    private var smoothedPre: [Float]
    private var peakHold: [Float]

    // ITU-R BS.1770 K-weighting biquad filters per channel (Stage 1 shelf + Stage 2 RLB HPF)
    private var kStage1L = BiquadFilterState()
    private var kStage2L = BiquadFilterState()
    private var kStage1R = BiquadFilterState()
    private var kStage2R = BiquadFilterState()
    private var configuredSampleRate: Double = 0

    // LUFS integration ring buffers (block energy @ ~20ms resolution)
    private var lufsBlocks: [Double]
    private let maxShortTermBlocks = 150  // 3.0s @ 20ms blocks
    private let momentaryBlocks = 20      // 400ms @ 20ms blocks
    private var lufsWriteIndex = 0
    private var lufsBlockCount = 0
    private var blockEnergyAccum: Double = 0
    private var blockSampleAccum: Int = 0

    private var lastPeakL: Float = -60
    private var lastPeakR: Float = -60
    private var lastRmsL: Float = -60
    private var lastRmsR: Float = -60
    private var lastMomentaryLUFS: Float = -60
    private var lastShortTermLUFS: Float = -60
    private var clipHoldCounter: Int = 0

    public init(fftSize: Int = 2048, bandCount: Int = AudioMeterSnapshot.spectrumBandCount) {
        self.fftSize = fftSize
        self.bandCount = bandCount
        self.log2n = vDSP_Length(log2(Double(fftSize)))
        self.fftSetup = vDSP_create_fftsetup(self.log2n, FFTRadix(kFFTRadix2))!

        self.window = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&self.window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))

        self.windowedBuffer = [Float](repeating: 0, count: fftSize)
        self.realPart = [Float](repeating: 0, count: fftSize / 2)
        self.imagPart = [Float](repeating: 0, count: fftSize / 2)
        self.magnitudes = [Float](repeating: 0, count: fftSize / 2)

        self.smoothedPost = [Float](repeating: 0, count: bandCount)
        self.smoothedPre = [Float](repeating: 0, count: bandCount)
        self.peakHold = [Float](repeating: 0, count: bandCount)
        self.lufsBlocks = [Double](repeating: 0, count: maxShortTermBlocks)

        configureKWeighting(sampleRate: 48_000.0)
    }

    deinit {
        vDSP_destroy_fftsetup(fftSetup)
    }

    public func reset() {
        smoothedPost = [Float](repeating: 0, count: bandCount)
        smoothedPre = [Float](repeating: 0, count: bandCount)
        peakHold = [Float](repeating: 0, count: bandCount)
        lufsBlocks = [Double](repeating: 0, count: maxShortTermBlocks)
        lufsWriteIndex = 0
        lufsBlockCount = 0
        blockEnergyAccum = 0
        blockSampleAccum = 0
        kStage1L.reset()
        kStage2L.reset()
        kStage1R.reset()
        kStage2R.reset()
        lastPeakL = -60
        lastPeakR = -60
        lastRmsL = -60
        lastRmsR = -60
        lastMomentaryLUFS = -60
        lastShortTermLUFS = -60
        clipHoldCounter = 0
    }

    /// Processes a pre-EQ buffer solely for the ghost Pre-EQ spectrum trace.
    public func analyzePreEQ(buffer: AVAudioPCMBuffer) {
        guard let channels = buffer.floatChannelData else { return }
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return }
        let sampleRate = buffer.format.sampleRate
        let channelCount = Int(buffer.format.channelCount)

        computeSpectrum(
            left: channels[0],
            right: channelCount > 1 ? channels[1] : channels[0],
            frameCount: frameCount,
            sampleRate: sampleRate,
            target: &smoothedPre,
            updatePeakHold: false
        )
    }

    /// Processes the post-EQ / post-dynamics output buffer for meters, LUFS, and live FFT.
    public func analyzePostEQ(buffer: AVAudioPCMBuffer, gainReductionDB: Float) -> AudioMeterSnapshot {
        guard let channels = buffer.floatChannelData else { return .silent }
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return .silent }

        let sampleRate = buffer.format.sampleRate
        if abs(sampleRate - configuredSampleRate) > 1.0 {
            configureKWeighting(sampleRate: sampleRate)
        }

        let channelCount = Int(buffer.format.channelCount)
        let left = channels[0]
        let right = channelCount > 1 ? channels[1] : channels[0]

        // 1. Stereo Peak & RMS in dBFS using vDSP
        var peakL: Float = 0
        var peakR: Float = 0
        var rmsL: Float = 0
        var rmsR: Float = 0

        vDSP_maxmgv(left, 1, &peakL, vDSP_Length(frameCount))
        vDSP_maxmgv(right, 1, &peakR, vDSP_Length(frameCount))
        vDSP_rmsqv(left, 1, &rmsL, vDSP_Length(frameCount))
        vDSP_rmsqv(right, 1, &rmsR, vDSP_Length(frameCount))

        let peakLDB = linearToDB(peakL)
        let peakRDB = linearToDB(peakR)
        let rmsLDB = linearToDB(rmsL)
        let rmsRDB = linearToDB(rmsR)

        // Smooth decay ballistics
        lastPeakL = peakLDB > lastPeakL ? peakLDB : max(peakLDB, lastPeakL - 1.8)
        lastPeakR = peakRDB > lastPeakR ? peakRDB : max(peakRDB, lastPeakR - 1.8)
        lastRmsL = rmsLDB * 0.35 + lastRmsL * 0.65
        lastRmsR = rmsRDB * 0.35 + lastRmsR * 0.65

        if peakL >= 0.992 || peakR >= 0.992 {
            clipHoldCounter = 24
        } else if clipHoldCounter > 0 {
            clipHoldCounter -= 1
        }

        // 2. K-Weighted LUFS Integration (Momentary 400ms & Short-Term 3s)
        updateLUFS(left: left, right: right, frameCount: frameCount, sampleRate: sampleRate)

        // 3. 64-Band Log-Spaced FFT Spectrum + Peak Hold
        computeSpectrum(
            left: left,
            right: right,
            frameCount: frameCount,
            sampleRate: sampleRate,
            target: &smoothedPost,
            updatePeakHold: true
        )

        return AudioMeterSnapshot(
            peakLeftDB: lastPeakL,
            peakRightDB: lastPeakR,
            rmsLeftDB: lastRmsL,
            rmsRightDB: lastRmsR,
            momentaryLUFS: lastMomentaryLUFS,
            shortTermLUFS: lastShortTermLUFS,
            gainReductionDB: gainReductionDB,
            isClipping: clipHoldCounter > 0,
            spectrumPost: smoothedPost,
            spectrumPre: smoothedPre,
            spectrumPeakHold: peakHold
        )
    }

    // MARK: - Private DSP Helpers

    private func computeSpectrum(
        left: UnsafePointer<Float>,
        right: UnsafePointer<Float>,
        frameCount: Int,
        sampleRate: Double,
        target: inout [Float],
        updatePeakHold: Bool
    ) {
        let count = min(frameCount, fftSize)

        // Mono sum + Hann window
        for i in 0..<count {
            windowedBuffer[i] = 0.5 * (left[i] + right[i]) * window[i]
        }
        if count < fftSize {
            for i in count..<fftSize {
                windowedBuffer[i] = 0
            }
        }

        let halfN = fftSize / 2
        realPart.withUnsafeMutableBufferPointer { realBuf in
            imagPart.withUnsafeMutableBufferPointer { imagBuf in
                var splitComplex = DSPSplitComplex(
                    realp: realBuf.baseAddress!,
                    imagp: imagBuf.baseAddress!
                )

                windowedBuffer.withUnsafeBytes { rawBytes in
                    let complexPtr = rawBytes.bindMemory(to: DSPComplex.self)
                    vDSP_ctoz(complexPtr.baseAddress!, 2, &splitComplex, 1, vDSP_Length(halfN))
                }

                vDSP_fft_zrip(fftSetup, &splitComplex, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&splitComplex, 1, &magnitudes, 1, vDSP_Length(halfN))
            }
        }

        // Convert squared magnitudes to normalized 0...1 dB display across 64 log bands (20 Hz - 20 kHz)
        let binHz = sampleRate / Double(fftSize)
        let scale = 1.0 / Float(fftSize * fftSize)
        let minDisplayDB: Float = -78.0
        let maxDisplayDB: Float = -6.0
        let dbRange = maxDisplayDB - minDisplayDB

        for band in 0..<bandCount {
            let fLow = Double(EQCoordinateMath.normalizedXToFrequency(Double(band) / Double(bandCount)))
            let fHigh = Double(EQCoordinateMath.normalizedXToFrequency(Double(band + 1) / Double(bandCount)))

            let startBin = max(1, min(halfN - 1, Int(floor(fLow / binHz))))
            let endBin = max(startBin, min(halfN - 1, Int(ceil(fHigh / binHz))))

            var maxMagSq: Float = 0
            for bin in startBin...endBin {
                if magnitudes[bin] > maxMagSq {
                    maxMagSq = magnitudes[bin]
                }
            }

            let power = max(maxMagSq * scale, 1e-12)
            let db = 10.0 * log10f(power)
            let normalized = min(max((db - minDisplayDB) / dbRange, 0.0), 1.0)

            let prev = target[band]
            let smoothed = normalized > prev
                ? prev * 0.35 + normalized * 0.65
                : prev * 0.80 + normalized * 0.20
            target[band] = smoothed

            if updatePeakHold {
                if smoothed >= peakHold[band] {
                    peakHold[band] = smoothed
                } else {
                    peakHold[band] = max(0, peakHold[band] - 0.008)
                }
            }
        }
    }

    private func updateLUFS(
        left: UnsafePointer<Float>,
        right: UnsafePointer<Float>,
        frameCount: Int,
        sampleRate: Double
    ) {
        let samplesPerBlock = max(1, Int(sampleRate * 0.02)) // 20 ms hop

        for i in 0..<frameCount {
            let yL = kStage2L.process(kStage1L.process(left[i]))
            let yR = kStage2R.process(kStage1R.process(right[i]))
            blockEnergyAccum += Double(yL * yL + yR * yR)
            blockSampleAccum += 1

            if blockSampleAccum >= samplesPerBlock {
                let meanSquare = blockEnergyAccum / Double(blockSampleAccum)
                lufsBlocks[lufsWriteIndex] = meanSquare
                lufsWriteIndex = (lufsWriteIndex + 1) % maxShortTermBlocks
                lufsBlockCount = min(lufsBlockCount + 1, maxShortTermBlocks)
                blockEnergyAccum = 0
                blockSampleAccum = 0
            }
        }

        if lufsBlockCount > 0 {
            let mCount = min(lufsBlockCount, momentaryBlocks)
            var mSum = 0.0
            for offset in 0..<mCount {
                let idx = (lufsWriteIndex - 1 - offset + maxShortTermBlocks) % maxShortTermBlocks
                mSum += lufsBlocks[idx]
            }
            let mPower = max(mSum / Double(mCount), 1e-10)
            lastMomentaryLUFS = max(-60.0, Float(-0.691 + 10.0 * log10(mPower)))

            var sSum = 0.0
            for offset in 0..<lufsBlockCount {
                let idx = (lufsWriteIndex - 1 - offset + maxShortTermBlocks) % maxShortTermBlocks
                sSum += lufsBlocks[idx]
            }
            let sPower = max(sSum / Double(lufsBlockCount), 1e-10)
            lastShortTermLUFS = max(-60.0, Float(-0.691 + 10.0 * log10(sPower)))
        }
    }

    private func configureKWeighting(sampleRate: Double) {
        configuredSampleRate = sampleRate
        // ITU-R BS.1770-4 Stage 1: +4 dB high-shelf acoustic head model (~1681.97 Hz)
        let shelfBand = EQBand(id: 98, frequency: 1681.97, gain: 4.0, q: 0.707, filterType: .highShelf, isEnabled: true)
        let stage1 = BiquadCoefficients.make(for: shelfBand, sampleRate: sampleRate)
        // ITU-R BS.1770-4 Stage 2: RLB high-pass filter (~38.13 Hz)
        let hpfBand = EQBand(id: 99, frequency: 38.13, gain: 0.0, q: 0.50, filterType: .highPass, isEnabled: true)
        let stage2 = BiquadCoefficients.make(for: hpfBand, sampleRate: sampleRate)

        kStage1L = BiquadFilterState(coeffs: stage1)
        kStage2L = BiquadFilterState(coeffs: stage2)
        kStage1R = BiquadFilterState(coeffs: stage1)
        kStage2R = BiquadFilterState(coeffs: stage2)
    }

    @inline(__always)
    private func linearToDB(_ value: Float) -> Float {
        guard value > 1e-6 else { return -60.0 }
        return max(-60.0, 20.0 * log10f(value))
    }
}
