import Foundation

// MARK: - Spotify 6-Band & Car Head-Unit Curve Translator

public struct TranslatedEQBand: Identifiable, Equatable, Sendable {
    public let id: Int
    public let label: String
    public let frequencyHz: Double
    public let gainDB: Double          // Clamped to target range (e.g. -12 ... +12 dB)
    public let normalizedSlider: Double // 0.0 (bottom) ... 1.0 (top), 0.5 = flat

    public var percentFromCenter: Int {
        Int(((normalizedSlider - 0.5) * 200.0).rounded())
    }

    public var formattedDB: String {
        gainDB >= 0 ? String(format: "+%.1f dB", gainDB) : String(format: "%.1f dB", gainDB)
    }
}

public struct CarHeadUnitToneTranslation: Equatable, Sendable {
    public let bassSteps: Int    // -6 ... +6 typical car head-unit scale
    public let midSteps: Int     // -6 ... +6
    public let trebleSteps: Int  // -6 ... +6
    public let bassDB: Double
    public let midDB: Double
    public let trebleDB: Double
}

public enum SpotifyEQTranslator {
    /// Spotify iOS Settings -> Playback -> Equalizer uses 6 fixed bands.
    public static let spotifyBands: [(label: String, freq: Double)] = [
        ("60 Hz", 60),
        ("150 Hz", 150),
        ("400 Hz", 400),
        ("1 kHz", 1_000),
        ("2.4 kHz", 2_400),
        ("15 kHz", 15_000)
    ]

    /// Analytically evaluates the active 10-band Parametric/Graphic EQ transfer function
    /// at Spotify's 6 fixed frequencies so users can mirror their exact car tune into Spotify iOS.
    public static func translateToSpotify6Band(
        configuration: EQConfiguration,
        sampleRate: Double = 48_000.0
    ) -> [TranslatedEQBand] {
        let maxSpotifyDB = 12.0
        return spotifyBands.enumerated().map { idx, item in
            let rawDB = EQCoordinateMath.compositeMagnitudeDB(
                bands: configuration.bands,
                at: item.freq,
                sampleRate: sampleRate
            )
            let clamped = min(max(rawDB, -maxSpotifyDB), maxSpotifyDB)
            let normalized = (clamped + maxSpotifyDB) / (2.0 * maxSpotifyDB)
            return TranslatedEQBand(
                id: idx,
                label: item.label,
                frequencyHz: item.freq,
                gainDB: clamped,
                normalizedSlider: normalized
            )
        }
    }

    /// Computes a 3-band Bass / Mid / Treble approximation for factory CarPlay head-unit tone menus.
    public static func translateToCarHeadUnit(
        configuration: EQConfiguration,
        sampleRate: Double = 48_000.0
    ) -> CarHeadUnitToneTranslation {
        let bassDB = averageDB(bands: configuration.bands, freqs: [55, 80, 120], sampleRate: sampleRate)
        let midDB = averageDB(bands: configuration.bands, freqs: [500, 1_000, 2_000], sampleRate: sampleRate)
        let trebleDB = averageDB(bands: configuration.bands, freqs: [6_000, 10_000, 14_000], sampleRate: sampleRate)

        func toSteps(_ db: Double) -> Int {
            let scaled = (db / 12.0) * 6.0
            return max(-6, min(6, Int(scaled.rounded())))
        }

        return CarHeadUnitToneTranslation(
            bassSteps: toSteps(bassDB),
            midSteps: toSteps(midDB),
            trebleSteps: toSteps(trebleDB),
            bassDB: bassDB,
            midDB: midDB,
            trebleDB: trebleDB
        )
    }

    /// Produces a clean copyable cheat-sheet for saving or sharing car EQ setups.
    public static func formattedSummary(presetName: String, configuration: EQConfiguration) -> String {
        let sp = translateToSpotify6Band(configuration: configuration)
        let hu = translateToCarHeadUnit(configuration: configuration)
        let spLines = sp.map { "  \($0.label): \($0.formattedDB) (\($0.percentFromCenter >= 0 ? "+" : "")\($0.percentFromCenter)%)" }
            .joined(separator: "\n")

        return """
        AirEQ Pro — CarPlay / Spotify Curve Export (\(presetName))
        --------------------------------------------------
        Spotify iOS 6-Band Equivalent (Settings -> Playback -> Equalizer):
        \(spLines)

        Car Head Unit 3-Band Tone Equivalent (-6 to +6):
          Bass: \(hu.bassSteps >= 0 ? "+\(hu.bassSteps)" : "\(hu.bassSteps)")
          Mid:  \(hu.midSteps >= 0 ? "+\(hu.midSteps)" : "\(hu.midSteps)")
          Treble: \(hu.trebleSteps >= 0 ? "+\(hu.trebleSteps)" : "\(hu.trebleSteps)")
        """
    }

    private static func averageDB(bands: [EQBand], freqs: [Double], sampleRate: Double) -> Double {
        guard !freqs.isEmpty else { return 0 }
        let sum = freqs.reduce(0.0) { acc, f in
            acc + EQCoordinateMath.compositeMagnitudeDB(bands: bands, at: f, sampleRate: sampleRate)
        }
        return sum / Double(freqs.count)
    }
}
