import Foundation
import AVFoundation

// MARK: - Filter Types

public enum EQFilterType: String, Codable, CaseIterable, Sendable, Identifiable {
    case peak
    case lowShelf
    case highShelf
    case lowPass
    case highPass

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .peak: return "Bell"
        case .lowShelf: return "Low Shelf"
        case .highShelf: return "High Shelf"
        case .lowPass: return "Low Pass"
        case .highPass: return "High Pass"
        }
    }

    public var shortLabel: String {
        switch self {
        case .peak: return "PK"
        case .lowShelf: return "LS"
        case .highShelf: return "HS"
        case .lowPass: return "LP"
        case .highPass: return "HP"
        }
    }

    public var symbolName: String {
        switch self {
        case .peak: return "waveform.path"
        case .lowShelf: return "chart.line.uptrend.xyaxis"
        case .highShelf: return "chart.line.downtrend.xyaxis"
        case .lowPass: return "arrow.down.right"
        case .highPass: return "arrow.up.right"
        }
    }

    public var avFilterType: AVAudioUnitEQFilterType {
        switch self {
        case .peak: return .parametric
        case .lowShelf: return .lowShelf
        case .highShelf: return .highShelf
        case .lowPass: return .lowPass
        case .highPass: return .highPass
        }
    }
}

// MARK: - EQ Band

public struct EQBand: Codable, Equatable, Identifiable, Sendable {
    public let id: Int
    public var frequency: Float      // 20 Hz ... 20,000 Hz
    public var gain: Float           // -18 dB ... +18 dB
    public var q: Float              // 0.3 ... 12.0
    public var filterType: EQFilterType
    public var isEnabled: Bool

    public static let minFrequency: Float = 20.0
    public static let maxFrequency: Float = 20_000.0
    public static let minGainDB: Float = -18.0
    public static let maxGainDB: Float = 18.0
    public static let minQ: Float = 0.3
    public static let maxQ: Float = 12.0

    public static let isoFrequencies: [Float] = [
        31, 62, 125, 250, 500, 1_000, 2_000, 4_000, 8_000, 16_000
    ]

    public static let isoLabels: [String] = [
        "31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"
    ]

    public init(
        id: Int,
        frequency: Float,
        gain: Float = 0.0,
        q: Float = 1.41,
        filterType: EQFilterType = .peak,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.frequency = min(max(frequency, Self.minFrequency), Self.maxFrequency)
        self.gain = min(max(gain, Self.minGainDB), Self.maxGainDB)
        self.q = min(max(q, Self.minQ), Self.maxQ)
        self.filterType = filterType
        self.isEnabled = isEnabled
    }

    /// Converts Q factor into exact octave bandwidth expected by Apple's `AVAudioUnitEQ`.
    /// Formula: N = (2 / ln(2)) * asinh(1 / (2 * Q))
    public var bandwidthOctaves: Float {
        let clampedQ = max(q, 0.1)
        let bw = (2.0 / log(2.0)) * asinh(1.0 / (2.0 * Double(clampedQ)))
        return Float(min(max(bw, 0.05), 5.0))
    }

    public static func qFromBandwidth(_ octaves: Float) -> Float {
        let bw = Double(max(octaves, 0.05))
        let q = 1.0 / (2.0 * sinh((log(2.0) / 2.0) * bw))
        return Float(min(max(q, Double(minQ)), Double(maxQ)))
    }

    public var formattedFrequency: String {
        if frequency >= 1_000 {
            let kHz = frequency / 1_000
            return kHz >= 10 ? String(format: "%.1fk", kHz) : String(format: "%.2fk", kHz)
        }
        return String(format: "%.0f Hz", frequency)
    }

    public static var flatDefaultBands: [EQBand] {
        isoFrequencies.enumerated().map { index, freq in
            let type: EQFilterType
            if index == 0 {
                type = .lowShelf
            } else if index == isoFrequencies.count - 1 {
                type = .highShelf
            } else {
                type = .peak
            }
            return EQBand(id: index, frequency: freq, gain: 0.0, q: 1.41, filterType: type, isEnabled: true)
        }
    }
}

// MARK: - Dynamics (Compressor + True-Peak Limiter)

public struct DynamicsSettings: Codable, Equatable, Sendable {
    public var isCompressorEnabled: Bool
    public var thresholdDB: Float       // -40 ... 0 dB
    public var ratio: Float             // 1.0 ... 20.0
    public var attackMs: Float          // 0.5 ... 200 ms
    public var releaseMs: Float         // 10 ... 1000 ms
    public var kneeDB: Float            // 0 ... 12 dB
    public var makeupGainDB: Float      // 0 ... 24 dB

    public var isLimiterEnabled: Bool
    public var limiterCeilingDB: Float  // -6.0 ... -0.1 dBTP
    public var limiterReleaseMs: Float  // 5 ... 200 ms

    public init(
        isCompressorEnabled: Bool = false,
        thresholdDB: Float = -14.0,
        ratio: Float = 3.0,
        attackMs: Float = 12.0,
        releaseMs: Float = 120.0,
        kneeDB: Float = 4.0,
        makeupGainDB: Float = 1.5,
        isLimiterEnabled: Bool = true,
        limiterCeilingDB: Float = -0.3,
        limiterReleaseMs: Float = 40.0
    ) {
        self.isCompressorEnabled = isCompressorEnabled
        self.thresholdDB = thresholdDB
        self.ratio = ratio
        self.attackMs = attackMs
        self.releaseMs = releaseMs
        self.kneeDB = kneeDB
        self.makeupGainDB = makeupGainDB
        self.isLimiterEnabled = isLimiterEnabled
        self.limiterCeilingDB = limiterCeilingDB
        self.limiterReleaseMs = limiterReleaseMs
    }

    public static let studioDefault = DynamicsSettings()

    public static let carCabinControl = DynamicsSettings(
        isCompressorEnabled: true,
        thresholdDB: -18.0,
        ratio: 2.8,
        attackMs: 15.0,
        releaseMs: 160.0,
        kneeDB: 6.0,
        makeupGainDB: 2.5,
        isLimiterEnabled: true,
        limiterCeilingDB: -0.5,
        limiterReleaseMs: 35.0
    )
}

// MARK: - Full EQ Configuration

public struct EQConfiguration: Codable, Equatable, Sendable {
    public var bands: [EQBand]
    public var preampDB: Float
    public var autoGainEnabled: Bool
    public var isBypassed: Bool
    public var dynamics: DynamicsSettings

    public init(
        bands: [EQBand] = EQBand.flatDefaultBands,
        preampDB: Float = 0.0,
        autoGainEnabled: Bool = true,
        isBypassed: Bool = false,
        dynamics: DynamicsSettings = .studioDefault
    ) {
        self.bands = bands
        self.preampDB = min(max(preampDB, -18.0), 18.0)
        self.autoGainEnabled = autoGainEnabled
        self.isBypassed = isBypassed
        self.dynamics = dynamics
    }

    /// Estimates an RMS-preserving negative gain trim when bands are heavily boosted,
    /// keeping CarPlay head units from saturating or pumping the limiter.
    public var estimatedAutoGainOffsetDB: Float {
        guard autoGainEnabled else { return 0.0 }
        let activeGains = bands.filter(\.isEnabled).map(\.gain)
        guard !activeGains.isEmpty else { return 0.0 }
        let peakBoost = activeGains.max() ?? 0.0
        let avgGain = activeGains.reduce(0, +) / Float(activeGains.count)
        let trim = max(0.0, (peakBoost * 0.45) + max(0.0, avgGain * 0.55))
        return -min(trim, 12.0)
    }

    public var effectivePreampDB: Float {
        min(max(preampDB + estimatedAutoGainOffsetDB, -24.0), 18.0)
    }

    public static let flat = EQConfiguration()
}

// MARK: - Presets & Categories

public enum PresetCategory: String, Codable, CaseIterable, Sendable, Identifiable {
    case carPlay = "CarPlay"
    case studio = "Studio"
    case genre = "Genre"
    case custom = "Custom"

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .carPlay: return "car.fill"
        case .studio: return "slider.horizontal.3"
        case .genre: return "music.note"
        case .custom: return "star.fill"
        }
    }
}

public struct EQPreset: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var category: PresetCategory
    public var notes: String
    public var configuration: EQConfiguration
    public var isFactory: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        category: PresetCategory,
        notes: String = "",
        configuration: EQConfiguration,
        isFactory: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.notes = notes
        self.configuration = configuration
        self.isFactory = isFactory
        self.createdAt = createdAt
    }
}

// MARK: - UI & Engine Modes

public enum EQViewMode: String, CaseIterable, Sendable, Identifiable {
    case parametric = "Parametric"
    case graphic = "10-Band"
    case dynamics = "Dynamics"
    case carTools = "CarPlay"

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .parametric: return "waveform.path.ecg"
        case .graphic: return "slider.vertical.3"
        case .dynamics: return "gauge.with.dots.needle.67percent"
        case .carTools: return "car.circle.fill"
        }
    }
}

public enum ABSlot: String, CaseIterable, Sendable {
    case slotA = "A"
    case slotB = "B"
}

public enum TestSignalMode: String, CaseIterable, Sendable, Identifiable {
    case off = "Off"
    case pinkNoise = "Pink Noise"
    case whiteNoise = "White Noise"
    case sine60Hz = "60 Hz Sub"
    case sine1kHz = "1 kHz Ref"
    case logSweep = "20-20k Sweep"

    public var id: String { rawValue }
}

// MARK: - Real-Time Metering Snapshot

public struct AudioMeterSnapshot: Sendable {
    public static let spectrumBandCount = 64

    public var peakLeftDB: Float
    public var peakRightDB: Float
    public var rmsLeftDB: Float
    public var rmsRightDB: Float
    public var momentaryLUFS: Float
    public var shortTermLUFS: Float
    public var gainReductionDB: Float
    public var isClipping: Bool
    public var spectrumPost: [Float]
    public var spectrumPre: [Float]
    public var spectrumPeakHold: [Float]

    public init(
        peakLeftDB: Float = -60,
        peakRightDB: Float = -60,
        rmsLeftDB: Float = -60,
        rmsRightDB: Float = -60,
        momentaryLUFS: Float = -60,
        shortTermLUFS: Float = -60,
        gainReductionDB: Float = 0,
        isClipping: Bool = false,
        spectrumPost: [Float] = Array(repeating: 0, count: AudioMeterSnapshot.spectrumBandCount),
        spectrumPre: [Float] = Array(repeating: 0, count: AudioMeterSnapshot.spectrumBandCount),
        spectrumPeakHold: [Float] = Array(repeating: 0, count: AudioMeterSnapshot.spectrumBandCount)
    ) {
        self.peakLeftDB = peakLeftDB
        self.peakRightDB = peakRightDB
        self.rmsLeftDB = rmsLeftDB
        self.rmsRightDB = rmsRightDB
        self.momentaryLUFS = momentaryLUFS
        self.shortTermLUFS = shortTermLUFS
        self.gainReductionDB = gainReductionDB
        self.isClipping = isClipping
        self.spectrumPost = spectrumPost
        self.spectrumPre = spectrumPre
        self.spectrumPeakHold = spectrumPeakHold
    }

    public static let silent = AudioMeterSnapshot()
}

// MARK: - Audio Track Model

public struct AudioTrack: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let url: URL
    public let title: String
    public let artist: String
    public let album: String
    public let duration: TimeInterval
    public let artworkData: Data?

    public init(
        id: UUID = UUID(),
        url: URL,
        title: String,
        artist: String = "Local Audio",
        album: String = "",
        duration: TimeInterval = 0,
        artworkData: Data? = nil
    ) {
        self.id = id
        self.url = url
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.artworkData = artworkData
    }

    public var formattedDuration: String {
        let total = max(0, Int(duration.rounded()))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
