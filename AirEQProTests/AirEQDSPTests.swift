import XCTest
@testable import AirEQPro

final class AirEQDSPTests: XCTestCase {

    // MARK: - Biquad & Frequency Response Math

    func testFlatEQProducesZeroDBAcrossSpectrum() {
        let bands = EQBand.flatDefaultBands
        for freq in [30.0, 100.0, 500.0, 1_000.0, 4_000.0, 12_000.0] {
            let db = EQCoordinateMath.compositeMagnitudeDB(bands: bands, at: freq, sampleRate: 48_000.0)
            XCTAssertEqual(db, 0.0, accuracy: 0.01, "Flat EQ should measure 0 dB at \(freq) Hz")
        }
    }

    func testPeakFilterGainMatchesTargetAtCenterFrequency() {
        let band = EQBand(id: 0, frequency: 1_000.0, gain: 6.0, q: 1.41, filterType: .peak, isEnabled: true)
        let coeffs = BiquadCoefficients.make(for: band, sampleRate: 48_000.0)
        let dbAtCenter = coeffs.magnitudeDB(at: 1_000.0, sampleRate: 48_000.0)
        let dbFarAway = coeffs.magnitudeDB(at: 40.0, sampleRate: 48_000.0)

        XCTAssertEqual(dbAtCenter, 6.0, accuracy: 0.05)
        XCTAssertEqual(dbFarAway, 0.0, accuracy: 0.1)
    }

    func testHighPassFilterAttenuatesSubBass() {
        let hpf = EQBand(id: 0, frequency: 100.0, gain: 0.0, q: 0.707, filterType: .highPass, isEnabled: true)
        let coeffs = BiquadCoefficients.make(for: hpf, sampleRate: 48_000.0)
        let subDB = coeffs.magnitudeDB(at: 25.0, sampleRate: 48_000.0)
        let passDB = coeffs.magnitudeDB(at: 2_000.0, sampleRate: 48_000.0)

        XCTAssertLessThan(subDB, -20.0)
        XCTAssertEqual(passDB, 0.0, accuracy: 0.1)
    }

    func testQAndOctaveBandwidthRoundTrip() {
        let originalQ: Float = 2.0
        let band = EQBand(id: 0, frequency: 1_000.0, gain: 0, q: originalQ)
        let recoveredQ = EQBand.qFromBandwidth(band.bandwidthOctaves)
        XCTAssertEqual(recoveredQ, originalQ, accuracy: 0.02)
    }

    func testLogFrequencyCoordinateRoundTrip() {
        for freq: Float in [20, 62, 250, 1_000, 4_000, 16_000, 20_000] {
            let nx = EQCoordinateMath.frequencyToNormalizedX(freq)
            let back = EQCoordinateMath.normalizedXToFrequency(nx)
            XCTAssertEqual(back, freq, accuracy: max(0.5, freq * 0.002))
        }
    }

    // MARK: - RealtimeDSPProcessor (AUv3 Core)

    func testBrickwallLimiterPreventsDigitalClipping() {
        var config = EQConfiguration.flat
        config.autoGainEnabled = false
        config.preampDB = 12.0 // Heavy +12 dB drive
        config.dynamics.isLimiterEnabled = true
        config.dynamics.limiterCeilingDB = -1.0 // ~0.891 linear

        let dsp = RealtimeDSPProcessor(sampleRate: 48_000.0, configuration: config)
        let frames = 4096
        var left = (0..<frames).map { i in Float(sin(2.0 * .pi * 440.0 * Double(i) / 48_000.0)) * 0.9 }
        var right = left

        left.withUnsafeMutableBufferPointer { lBuf in
            right.withUnsafeMutableBufferPointer { rBuf in
                dsp.process(left: lBuf.baseAddress!, right: rBuf.baseAddress!, frameCount: frames)
            }
        }

        let ceilingLinear = powf(10.0, -1.0 / 20.0)
        let peakAfterWarmup = left.dropFirst(512).map(abs).max() ?? 0
        XCTAssertFalse(peakAfterWarmup.isNaN)
        XCTAssertLessThanOrEqual(peakAfterWarmup, ceilingLinear + 0.02)
    }

    // MARK: - Spotify 6-Band & Car Head-Unit Translator

    func testSpotifyTranslatorReflectsBassBoostAndCarHeadUnitTone() {
        var config = EQConfiguration.flat
        config.bands[1].gain = 6.0 // 62 Hz
        config.bands[2].gain = 4.0 // 125 Hz

        let spotify = SpotifyEQTranslator.translateToSpotify6Band(configuration: config)
        XCTAssertEqual(spotify.count, 6)
        XCTAssertGreaterThan(spotify[0].gainDB, 4.0, "60 Hz Spotify band should reflect +6 dB sub boost")

        let headUnit = SpotifyEQTranslator.translateToCarHeadUnit(configuration: config)
        XCTAssertGreaterThan(headUnit.bassSteps, 0)
    }

    // MARK: - State Store: A/B Compare, Undo/Redo, JSON Preset Round-Trip

    @MainActor
    func testStateStoreUndoRedoAndABCompare() throws {
        let suite = UserDefaults(suiteName: "AirEQDSPTests.\(UUID().uuidString)")!
        let store = EQStateStore(defaults: suite)
        store.flattenAllBands()

        // Edit Slot A
        store.updateBand(index: 1, gain: 6.5, recordUndo: true)
        XCTAssertEqual(store.configuration.bands[1].gain, 6.5, accuracy: 0.01)
        XCTAssertTrue(store.canUndo)

        // Undo -> Redo
        store.undo()
        XCTAssertEqual(store.configuration.bands[1].gain, 0.0, accuracy: 0.01)
        XCTAssertTrue(store.canRedo)
        store.redo()
        XCTAssertEqual(store.configuration.bands[1].gain, 6.5, accuracy: 0.01)

        // Switch to Slot B (independent) and back to Slot A
        store.selectSlot(.slotB)
        XCTAssertEqual(store.activeSlot, .slotB)
        XCTAssertEqual(store.configuration.bands[1].gain, 0.0, accuracy: 0.01)
        store.selectSlot(.slotA)
        XCTAssertEqual(store.configuration.bands[1].gain, 6.5, accuracy: 0.01)

        // JSON Export / Import round-trip
        store.saveCustomPreset(name: "Test Car Tune", notes: "Unit test preset")
        let jsonData = try store.exportPresetsJSON()
        let secondStore = EQStateStore(defaults: UserDefaults(suiteName: "AirEQDSPTests2.\(UUID().uuidString)")!)
        let count = try secondStore.importPresetsJSON(jsonData)
        XCTAssertEqual(count, 1)
        XCTAssertEqual(secondStore.customPresets.first?.name, "Test Car Tune")
    }
}
