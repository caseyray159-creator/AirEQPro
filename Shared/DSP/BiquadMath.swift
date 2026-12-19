import Foundation

// MARK: - Normalized Biquad Coefficients (RBJ Audio EQ Cookbook)

public struct BiquadCoefficients: Equatable, Sendable {
    public var b0: Double
    public var b1: Double
    public var b2: Double
    public var a1: Double
    public var a2: Double

    public static let unity = BiquadCoefficients(b0: 1, b1: 0, b2: 0, a1: 0, a2: 0)

    public init(b0: Double, b1: Double, b2: Double, a1: Double, a2: Double) {
        self.b0 = b0
        self.b1 = b1
        self.b2 = b2
        self.a1 = a1
        self.a2 = a2
    }

    /// Computes normalized RBJ biquad coefficients for a single EQ band at `sampleRate`.
    public static func make(for band: EQBand, sampleRate: Double) -> BiquadCoefficients {
        guard band.isEnabled, sampleRate > 0 else { return .unity }

        let nyquist = sampleRate * 0.495
        let fc = min(max(Double(band.frequency), 10.0), nyquist)
        let q = max(Double(band.q), 0.1)
        let gainDB = Double(band.gain)

        let omega = 2.0 * Double.pi * fc / sampleRate
        let sinW = sin(omega)
        let cosW = cos(omega)
        let alpha = sinW / (2.0 * q)
        let aAmp = pow(10.0, gainDB / 40.0)

        var b0: Double = 1
        var b1: Double = 0
        var b2: Double = 0
        var a0: Double = 1
        var a1: Double = 0
        var a2: Double = 0

        switch band.filterType {
        case .peak:
            if abs(gainDB) < 0.001 { return .unity }
            b0 = 1.0 + alpha * aAmp
            b1 = -2.0 * cosW
            b2 = 1.0 - alpha * aAmp
            a0 = 1.0 + alpha / aAmp
            a1 = -2.0 * cosW
            a2 = 1.0 - alpha / aAmp

        case .lowShelf:
            if abs(gainDB) < 0.001 { return .unity }
            let shelfAlpha = sinW / 2.0 * sqrt((aAmp + 1.0 / aAmp) * (1.0 / max(min(q, 2.0), 0.3) - 1.0) + 2.0)
            let twoSqrtAAlpha = 2.0 * sqrt(aAmp) * shelfAlpha
            b0 = aAmp * ((aAmp + 1.0) - (aAmp - 1.0) * cosW + twoSqrtAAlpha)
            b1 = 2.0 * aAmp * ((aAmp - 1.0) - (aAmp + 1.0) * cosW)
            b2 = aAmp * ((aAmp + 1.0) - (aAmp - 1.0) * cosW - twoSqrtAAlpha)
            a0 = (aAmp + 1.0) + (aAmp - 1.0) * cosW + twoSqrtAAlpha
            a1 = -2.0 * ((aAmp - 1.0) + (aAmp + 1.0) * cosW)
            a2 = (aAmp + 1.0) + (aAmp - 1.0) * cosW - twoSqrtAAlpha

        case .highShelf:
            if abs(gainDB) < 0.001 { return .unity }
            let shelfAlpha = sinW / 2.0 * sqrt((aAmp + 1.0 / aAmp) * (1.0 / max(min(q, 2.0), 0.3) - 1.0) + 2.0)
            let twoSqrtAAlpha = 2.0 * sqrt(aAmp) * shelfAlpha
            b0 = aAmp * ((aAmp + 1.0) + (aAmp - 1.0) * cosW + twoSqrtAAlpha)
            b1 = -2.0 * aAmp * ((aAmp - 1.0) + (aAmp + 1.0) * cosW)
            b2 = aAmp * ((aAmp + 1.0) + (aAmp - 1.0) * cosW - twoSqrtAAlpha)
            a0 = (aAmp + 1.0) - (aAmp - 1.0) * cosW + twoSqrtAAlpha
            a1 = 2.0 * ((aAmp - 1.0) - (aAmp + 1.0) * cosW)
            a2 = (aAmp + 1.0) - (aAmp - 1.0) * cosW - twoSqrtAAlpha

        case .lowPass:
            b0 = (1.0 - cosW) / 2.0
            b1 = 1.0 - cosW
            b2 = (1.0 - cosW) / 2.0
            a0 = 1.0 + alpha
            a1 = -2.0 * cosW
            a2 = 1.0 - alpha

        case .highPass:
            b0 = (1.0 + cosW) / 2.0
            b1 = -(1.0 + cosW)
            b2 = (1.0 + cosW) / 2.0
            a0 = 1.0 + alpha
            a1 = -2.0 * cosW
            a2 = 1.0 - alpha
        }

        let invA0 = 1.0 / a0
        return BiquadCoefficients(
            b0: b0 * invA0,
            b1: b1 * invA0,
            b2: b2 * invA0,
            a1: a1 * invA0,
            a2: a2 * invA0
        )
    }

    /// Evaluates exact transfer function magnitude |H(e^{jw})| in dB at `frequency`.
    public func magnitudeDB(at frequency: Double, sampleRate: Double) -> Double {
        let w = 2.0 * Double.pi * frequency / sampleRate
        let phi = pow(sin(w * 0.5), 2.0)

        let numSum = b0 + b1 + b2
        let denSum = 1.0 + a1 + a2

        let numSq = numSum * numSum - 4.0 * (b0 * b1 + 4.0 * b0 * b2 + b1 * b2) * phi + 16.0 * b0 * b2 * phi * phi
        let denSq = denSum * denSum - 4.0 * (a1 + 4.0 * a2 + a1 * a2) * phi + 16.0 * a2 * phi * phi

        let ratio = max(numSq, 1e-18) / max(denSq, 1e-18)
        return 10.0 * log10(ratio)
    }
}

// MARK: - Direct Form II Transposed Stateful Filter

public struct BiquadFilterState: Sendable {
    public var coeffs: BiquadCoefficients
    private var z1: Double = 0
    private var z2: Double = 0

    public init(coeffs: BiquadCoefficients = .unity) {
        self.coeffs = coeffs
    }

    @inline(__always)
    public mutating func process(_ input: Float) -> Float {
        let x = Double(input)
        let y = coeffs.b0 * x + z1
        z1 = coeffs.b1 * x - coeffs.a1 * y + z2
        z2 = coeffs.b2 * x - coeffs.a2 * y
        return Float(y)
    }

    public mutating func reset() {
        z1 = 0
        z2 = 0
    }
}

// MARK: - EQ Curve & Coordinate Helpers

public enum EQCoordinateMath {
    public static let minFreq: Double = 20.0
    public static let maxFreq: Double = 20_000.0
    public static let minGainDB: Double = -18.0
    public static let maxGainDB: Double = 18.0

    private static let logMin = log10(minFreq)
    private static let logMax = log10(maxFreq)
    private static let logSpan = logMax - logMin

    /// Maps frequency (20 Hz ... 20 kHz) to normalized horizontal position (0 ... 1).
    public static func frequencyToNormalizedX(_ frequency: Float) -> Double {
        let clamped = min(max(Double(frequency), minFreq), maxFreq)
        return (log10(clamped) - logMin) / logSpan
    }

    /// Maps normalized horizontal position (0 ... 1) to logarithmic frequency (20 Hz ... 20 kHz).
    public static func normalizedXToFrequency(_ x: Double) -> Float {
        let clamped = min(max(x, 0.0), 1.0)
        return Float(pow(10.0, logMin + clamped * logSpan))
    }

    /// Maps gain (-18 ... +18 dB) to normalized vertical position (0 = top/+18dB, 1 = bottom/-18dB).
    public static func gainToNormalizedY(_ gainDB: Float) -> Double {
        let clamped = min(max(Double(gainDB), minGainDB), maxGainDB)
        return (maxGainDB - clamped) / (maxGainDB - minGainDB)
    }

    /// Maps normalized vertical position (0 = top, 1 = bottom) to gain (-18 ... +18 dB).
    public static func normalizedYToGain(_ y: Double) -> Float {
        let clamped = min(max(y, 0.0), 1.0)
        return Float(maxGainDB - clamped * (maxGainDB - minGainDB))
    }

    /// Evaluates total composite EQ gain in dB at a target frequency across all enabled bands.
    public static func compositeMagnitudeDB(
        bands: [EQBand],
        at frequency: Double,
        sampleRate: Double = 48_000.0
    ) -> Double {
        var totalDB = 0.0
        for band in bands where band.isEnabled {
            let coeffs = BiquadCoefficients.make(for: band, sampleRate: sampleRate)
            totalDB += coeffs.magnitudeDB(at: frequency, sampleRate: sampleRate)
        }
        return totalDB
    }

    /// Samples the full EQ response curve into `pointCount` log-spaced (normalizedX, gainDB) pairs.
    public static func sampleCompositeCurve(
        bands: [EQBand],
        pointCount: Int = 180,
        sampleRate: Double = 48_000.0
    ) -> [(x: Double, gainDB: Double)] {
        let activeCoeffs = bands.filter(\.isEnabled).map {
            BiquadCoefficients.make(for: $0, sampleRate: sampleRate)
        }
        guard pointCount > 1 else { return [] }

        var result: [(Double, Double)] = []
        result.reserveCapacity(pointCount)

        for i in 0..<pointCount {
            let nx = Double(i) / Double(pointCount - 1)
            let freq = Double(normalizedXToFrequency(nx))
            var db = 0.0
            for c in activeCoeffs {
                db += c.magnitudeDB(at: freq, sampleRate: sampleRate)
            }
            result.append((nx, db))
        }
        return result
    }
}
