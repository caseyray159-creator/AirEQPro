import Foundation

public enum FactoryPresets {
    public static let all: [EQPreset] = [
        // MARK: CarPlay Cabin Acoustic Presets
        EQPreset(
            id: UUID(uuidString: "A1000001-0000-4000-8000-000000000001")!,
            name: "CarPlay Cabin Flat",
            category: .carPlay,
            notes: "Removes 250 Hz cabin boom & sub-30 Hz door rattle with protective CarPlay peak limiting.",
            configuration: EQConfiguration(
                bands: makeBands(
                    gains: [-1.5, 1.5, 0.5, -2.5, -0.5, 0.0, 1.0, 1.5, 1.0, 1.5],
                    types: [.highPass, .peak, .peak, .peak, .peak, .peak, .peak, .peak, .peak, .highShelf],
                    freqs: [30, 62, 125, 250, 500, 1000, 2000, 3800, 8000, 14000],
                    qs: [0.7, 1.2, 1.4, 1.8, 1.4, 1.4, 1.3, 1.2, 1.2, 0.8]
                ),
                preampDB: 0.0,
                autoGainEnabled: true,
                dynamics: .carCabinControl
            ),
            isFactory: true
        ),
        EQPreset(
            id: UUID(uuidString: "A1000001-0000-4000-8000-000000000002")!,
            name: "Highway Road Noise Comp",
            category: .carPlay,
            notes: "Compensates for 60-120 Hz tire & wind noise with gentle dynamics leveling for highway cruising.",
            configuration: EQConfiguration(
                bands: makeBands(
                    gains: [2.5, 4.0, 2.0, -2.0, -0.5, 0.5, 1.5, 2.8, 2.0, 2.5],
                    types: [.lowShelf, .peak, .peak, .peak, .peak, .peak, .peak, .peak, .peak, .highShelf]
                ),
                preampDB: -1.0,
                autoGainEnabled: true,
                dynamics: DynamicsSettings(
                    isCompressorEnabled: true,
                    thresholdDB: -20.0,
                    ratio: 3.2,
                    attackMs: 12.0,
                    releaseMs: 180.0,
                    kneeDB: 6.0,
                    makeupGainDB: 3.0,
                    isLimiterEnabled: true,
                    limiterCeilingDB: -0.5,
                    limiterReleaseMs: 35.0
                )
            ),
            isFactory: true
        ),
        EQPreset(
            id: UUID(uuidString: "A1000001-0000-4000-8000-000000000003")!,
            name: "Factory Door Speakers Fix",
            category: .carPlay,
            notes: "Cuts muddy 180-280 Hz plastic door panel resonance and restores sparkle to stock tweeters.",
            configuration: EQConfiguration(
                bands: makeBands(
                    gains: [0.0, 3.0, 1.0, -4.0, -1.5, 0.5, 1.5, 2.5, 3.5, 4.0],
                    types: [.highPass, .peak, .peak, .peak, .peak, .peak, .peak, .peak, .peak, .highShelf],
                    freqs: [35, 65, 125, 220, 480, 1000, 2200, 4000, 8500, 15000],
                    qs: [0.7, 1.3, 1.4, 2.2, 1.5, 1.4, 1.4, 1.2, 1.1, 0.8]
                ),
                preampDB: 0.0,
                autoGainEnabled: true,
                dynamics: .carCabinControl
            ),
            isFactory: true
        ),
        EQPreset(
            id: UUID(uuidString: "A1000001-0000-4000-8000-000000000004")!,
            name: "Subwoofer Tight & Punchy",
            category: .carPlay,
            notes: "Subsonic 28 Hz protection with deep 55 Hz punch and clean mid-bass crossover.",
            configuration: EQConfiguration(
                bands: makeBands(
                    gains: [0.0, 5.0, 2.5, -3.0, -1.0, 0.0, 0.5, 1.5, 2.0, 1.5],
                    types: [.highPass, .peak, .peak, .peak, .peak, .peak, .peak, .peak, .peak, .highShelf],
                    freqs: [28, 55, 110, 210, 500, 1000, 2000, 4000, 8000, 16000],
                    qs: [0.8, 1.4, 1.5, 2.0, 1.4, 1.4, 1.4, 1.3, 1.2, 0.8]
                ),
                preampDB: -1.5,
                autoGainEnabled: true,
                dynamics: .carCabinControl
            ),
            isFactory: true
        ),
        EQPreset(
            id: UUID(uuidString: "A1000001-0000-4000-8000-000000000005")!,
            name: "Vocal & Podcast Clarity",
            category: .carPlay,
            notes: "Filters engine rumble below 85 Hz and boosts 2.5-4 kHz intelligibility.",
            configuration: EQConfiguration(
                bands: makeBands(
                    gains: [0.0, -3.0, -2.0, -2.5, 0.5, 1.5, 3.0, 4.0, 1.5, -1.0],
                    types: [.highPass, .peak, .peak, .peak, .peak, .peak, .peak, .peak, .peak, .highShelf],
                    freqs: [85, 120, 200, 320, 600, 1200, 2500, 3800, 8000, 14000]
                ),
                preampDB: 0.0,
                autoGainEnabled: true,
                dynamics: DynamicsSettings(
                    isCompressorEnabled: true,
                    thresholdDB: -22.0,
                    ratio: 4.0,
                    attackMs: 8.0,
                    releaseMs: 140.0,
                    kneeDB: 5.0,
                    makeupGainDB: 4.0,
                    isLimiterEnabled: true,
                    limiterCeilingDB: -0.5,
                    limiterReleaseMs: 30.0
                )
            ),
            isFactory: true
        ),
        EQPreset(
            id: UUID(uuidString: "A1000001-0000-4000-8000-000000000006")!,
            name: "Late Night Loudness",
            category: .carPlay,
            notes: "Fletcher-Munson contour for rich low-volume night driving.",
            configuration: EQConfiguration(
                bands: makeBands(
                    gains: [4.0, 3.5, 1.5, -0.5, -1.0, -1.0, 0.0, 1.5, 3.0, 3.5],
                    types: [.lowShelf, .peak, .peak, .peak, .peak, .peak, .peak, .peak, .peak, .highShelf]
                ),
                preampDB: -1.0,
                autoGainEnabled: true,
                dynamics: .carCabinControl
            ),
            isFactory: true
        ),

        // MARK: Studio & Reference
        EQPreset(
            id: UUID(uuidString: "A1000001-0000-4000-8000-000000000010")!,
            name: "Studio Flat",
            category: .studio,
            notes: "Zero coloration reference curve with transparent -0.3 dBTP safety limiter.",
            configuration: .flat,
            isFactory: true
        ),
        EQPreset(
            id: UUID(uuidString: "A1000001-0000-4000-8000-000000000011")!,
            name: "Harman Target Warmth",
            category: .studio,
            notes: "Smooth +3.5 dB sub-bass shelf and natural upper-mid presence.",
            configuration: EQConfiguration(
                bands: makeBands(
                    gains: [3.5, 2.5, 0.5, -0.5, 0.0, 0.0, 1.0, 1.5, 0.5, -0.5],
                    types: [.lowShelf, .peak, .peak, .peak, .peak, .peak, .peak, .peak, .peak, .highShelf]
                ),
                preampDB: 0.0,
                autoGainEnabled: true,
                dynamics: .studioDefault
            ),
            isFactory: true
        ),

        // MARK: Genre Presets
        EQPreset(
            id: UUID(uuidString: "A1000001-0000-4000-8000-000000000020")!,
            name: "Hip-Hop & Deep Bass",
            category: .genre,
            notes: "Heavy 45-80 Hz sub extension, clean vocal pocket, crisp hi-hat shimmer.",
            configuration: EQConfiguration(
                bands: makeBands(
                    gains: [5.5, 4.5, 1.5, -2.0, -1.0, 0.5, 1.5, 1.0, 2.5, 3.0],
                    types: [.lowShelf, .peak, .peak, .peak, .peak, .peak, .peak, .peak, .peak, .highShelf]
                ),
                preampDB: -1.5,
                autoGainEnabled: true,
                dynamics: .carCabinControl
            ),
            isFactory: true
        ),
        EQPreset(
            id: UUID(uuidString: "A1000001-0000-4000-8000-000000000021")!,
            name: "Electronic / Club",
            category: .genre,
            notes: "Tight kick transient, recessed mids, energetic synth sparkle.",
            configuration: EQConfiguration(
                bands: makeBands(
                    gains: [4.5, 3.5, 2.0, -1.5, -2.0, -0.5, 1.5, 3.0, 3.5, 2.5],
                    types: [.lowShelf, .peak, .peak, .peak, .peak, .peak, .peak, .peak, .peak, .highShelf]
                ),
                preampDB: -1.0,
                autoGainEnabled: true,
                dynamics: .carCabinControl
            ),
            isFactory: true
        ),
        EQPreset(
            id: UUID(uuidString: "A1000001-0000-4000-8000-000000000022")!,
            name: "Rock & Live Energy",
            category: .genre,
            notes: "Punchy drums, forward electric guitars, open cymbal air.",
            configuration: EQConfiguration(
                bands: makeBands(
                    gains: [2.5, 3.0, 1.5, -1.0, -0.5, 1.0, 2.5, 3.0, 2.0, 1.5],
                    types: [.lowShelf, .peak, .peak, .peak, .peak, .peak, .peak, .peak, .peak, .highShelf]
                ),
                preampDB: 0.0,
                autoGainEnabled: true,
                dynamics: .studioDefault
            ),
            isFactory: true
        ),
        EQPreset(
            id: UUID(uuidString: "A1000001-0000-4000-8000-000000000023")!,
            name: "Acoustic & Jazz",
            category: .genre,
            notes: "Warm upright bass, silky midrange, delicate acoustic string detail.",
            configuration: EQConfiguration(
                bands: makeBands(
                    gains: [1.5, 2.0, 1.0, 0.5, 0.0, 0.5, 1.0, 1.5, 2.0, 1.0],
                    types: [.lowShelf, .peak, .peak, .peak, .peak, .peak, .peak, .peak, .peak, .highShelf]
                ),
                preampDB: 0.0,
                autoGainEnabled: true,
                dynamics: .studioDefault
            ),
            isFactory: true
        )
    ]

    private static func makeBands(
        gains: [Float],
        types: [EQFilterType],
        freqs: [Float] = EQBand.isoFrequencies,
        qs: [Float] = Array(repeating: 1.41, count: 10)
    ) -> [EQBand] {
        (0..<10).map { i in
            EQBand(
                id: i,
                frequency: freqs[i],
                gain: gains[i],
                q: qs[i],
                filterType: types[i],
                isEnabled: true
            )
        }
    }
}
