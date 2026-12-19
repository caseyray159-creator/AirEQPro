import Foundation
import AudioToolbox
import AVFoundation
import os

/// Parameter addresses exposed to DAW hosts (GarageBand, AUM, Cubasis, Logic Pro for iOS).
public enum AirEQAUParameterAddress: AUParameterAddress {
    case preampDB = 0
    case bypass = 1
    case compEnabled = 2
    case compThreshold = 3
    case compRatio = 4
    case compMakeup = 5
    case limiterEnabled = 6
    case limiterCeiling = 7

    // Bands 0...9 use stride 10 starting at 100:
    // bandBase + 0: frequency, +1: gain, +2: q, +3: filterType, +4: enabled
    public static func bandBase(_ index: Int) -> AUParameterAddress {
        AUParameterAddress(100 + index * 10)
    }
}

/// Native AUv3 Audio Unit (`aufx` / `aeqp` / `AirE`) powered by `RealtimeDSPProcessor`.
/// Real-time audio render block performs zero heap allocations and zero locks on the sample path.
public final class AirEQAudioUnit: AUAudioUnit {
    private var inputBus: AUAudioUnitBus
    private var outputBus: AUAudioUnitBus
    private var _inputBusArray: AUAudioUnitBusArray!
    private var _outputBusArray: AUAudioUnitBusArray!
    private var _parameterTree: AUParameterTree!

    private let dspProcessor = RealtimeDSPProcessor(sampleRate: 48_000.0)
    private let configLock = OSAllocatedUnfairLock(initialState: EQConfiguration.flat)
    private var cachedConfiguration: EQConfiguration = .flat
    private var pcmBuffer: AVAudioPCMBuffer?

    public override init(
        componentDescription: AudioComponentDescription,
        options: AudioComponentInstantiationOptions = []
    ) throws {
        let defaultFormat = AVAudioFormat(standardFormatWithSampleRate: 48_000.0, channels: 2)!
        self.inputBus = try AUAudioUnitBus(format: defaultFormat)
        self.outputBus = try AUAudioUnitBus(format: defaultFormat)
        self.outputBus.maximumChannelCount = 2

        try super.init(componentDescription: componentDescription, options: options)

        self._inputBusArray = AUAudioUnitBusArray(audioUnit: self, busType: .input, busses: [inputBus])
        self._outputBusArray = AUAudioUnitBusArray(audioUnit: self, busType: .output, busses: [outputBus])

        buildParameterTree()
        maximumFramesToRender = 1024
    }

    public override var inputBusses: AUAudioUnitBusArray { _inputBusArray }
    public override var outputBusses: AUAudioUnitBusArray { _outputBusArray }
    public override var parameterTree: AUParameterTree? {
        get { _parameterTree }
        set { if let newValue { _parameterTree = newValue } }
    }

    public override func allocateRenderResources() throws {
        try super.allocateRenderResources()
        let format = outputBus.format
        dspProcessor.setSampleRate(format.sampleRate)
        pcmBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: maximumFramesToRender)
    }

    public override func deallocateRenderResources() {
        super.deallocateRenderResources()
        pcmBuffer = nil
        dspProcessor.reset()
    }

    /// Synchronizes an entire `EQConfiguration` (from preset load or SwiftUI drag) into the AUv3 DSP.
    public func applyConfiguration(_ config: EQConfiguration) {
        configLock.withLock { state in
            state = config
        }
        dspProcessor.applyConfiguration(config)
    }

    public func currentConfiguration() -> EQConfiguration {
        configLock.withLock { $0 }
    }

    // MARK: - State Persistence for DAW Projects

    public override var fullState: [String: Any]? {
        get {
            var state = super.fullState ?? [:]
            let config = currentConfiguration()
            if let data = try? JSONEncoder().encode(config) {
                state["AirEQConfigurationJSON"] = data
            }
            return state
        }
        set {
            super.fullState = newValue
            if let data = newValue?["AirEQConfigurationJSON"] as? Data,
               let decoded = try? JSONDecoder().decode(EQConfiguration.self, from: data) {
                applyConfiguration(decoded)
            }
        }
    }

    // MARK: - AUParameterTree

    private func buildParameterTree() {
        var params: [AUParameter] = [
            AUParameterTree.createParameter(withIdentifier: "preamp", name: "Preamp", address: AirEQAUParameterAddress.preampDB.rawValue, min: -18, max: 18, unit: .decibels, unitName: "dB", flags: [.flag_IsReadable, .flag_IsWritable], valueStrings: nil, dependentParameters: nil),
            AUParameterTree.createParameter(withIdentifier: "bypass", name: "Bypass", address: AirEQAUParameterAddress.bypass.rawValue, min: 0, max: 1, unit: .boolean, unitName: nil, flags: [.flag_IsReadable, .flag_IsWritable], valueStrings: nil, dependentParameters: nil),
            AUParameterTree.createParameter(withIdentifier: "compEnabled", name: "Compressor On", address: AirEQAUParameterAddress.compEnabled.rawValue, min: 0, max: 1, unit: .boolean, unitName: nil, flags: [.flag_IsReadable, .flag_IsWritable], valueStrings: nil, dependentParameters: nil),
            AUParameterTree.createParameter(withIdentifier: "compThreshold", name: "Comp Threshold", address: AirEQAUParameterAddress.compThreshold.rawValue, min: -40, max: 0, unit: .decibels, unitName: "dB", flags: [.flag_IsReadable, .flag_IsWritable], valueStrings: nil, dependentParameters: nil),
            AUParameterTree.createParameter(withIdentifier: "compRatio", name: "Comp Ratio", address: AirEQAUParameterAddress.compRatio.rawValue, min: 1, max: 20, unit: .ratio, unitName: nil, flags: [.flag_IsReadable, .flag_IsWritable], valueStrings: nil, dependentParameters: nil),
            AUParameterTree.createParameter(withIdentifier: "compMakeup", name: "Comp Makeup", address: AirEQAUParameterAddress.compMakeup.rawValue, min: 0, max: 24, unit: .decibels, unitName: "dB", flags: [.flag_IsReadable, .flag_IsWritable], valueStrings: nil, dependentParameters: nil),
            AUParameterTree.createParameter(withIdentifier: "limiterEnabled", name: "Limiter On", address: AirEQAUParameterAddress.limiterEnabled.rawValue, min: 0, max: 1, unit: .boolean, unitName: nil, flags: [.flag_IsReadable, .flag_IsWritable], valueStrings: nil, dependentParameters: nil),
            AUParameterTree.createParameter(withIdentifier: "limiterCeiling", name: "Limiter Ceiling", address: AirEQAUParameterAddress.limiterCeiling.rawValue, min: -6, max: -0.1, unit: .decibels, unitName: "dBTP", flags: [.flag_IsReadable, .flag_IsWritable], valueStrings: nil, dependentParameters: nil)
        ]

        for idx in 0..<10 {
            let base = AirEQAUParameterAddress.bandBase(idx)
            let label = EQBand.isoLabels[idx]
            params.append(contentsOf: [
                AUParameterTree.createParameter(withIdentifier: "b\(idx)_freq", name: "B\(idx + 1) Freq (\(label))", address: base + 0, min: 20, max: 20_000, unit: .hertz, unitName: "Hz", flags: [.flag_IsReadable, .flag_IsWritable, .flag_DisplayLogarithmic], valueStrings: nil, dependentParameters: nil),
                AUParameterTree.createParameter(withIdentifier: "b\(idx)_gain", name: "B\(idx + 1) Gain", address: base + 1, min: -18, max: 18, unit: .decibels, unitName: "dB", flags: [.flag_IsReadable, .flag_IsWritable], valueStrings: nil, dependentParameters: nil),
                AUParameterTree.createParameter(withIdentifier: "b\(idx)_q", name: "B\(idx + 1) Q", address: base + 2, min: 0.3, max: 12.0, unit: .generic, unitName: "Q", flags: [.flag_IsReadable, .flag_IsWritable], valueStrings: nil, dependentParameters: nil),
                AUParameterTree.createParameter(withIdentifier: "b\(idx)_on", name: "B\(idx + 1) On", address: base + 4, min: 0, max: 1, unit: .boolean, unitName: nil, flags: [.flag_IsReadable, .flag_IsWritable], valueStrings: nil, dependentParameters: nil)
            ])
        }

        _parameterTree = AUParameterTree.createTree(withChildren: params)
        _parameterTree.implementorValueObserver = { [weak self] param, value in
            guard let self else { return }
            var cfg = self.currentConfiguration()
            self.mutateConfig(&cfg, address: param.address, value: value)
            self.applyConfiguration(cfg)
        }
        _parameterTree.implementorValueProvider = { [weak self] param in
            guard let self else { return 0 }
            return self.readConfig(self.currentConfiguration(), address: param.address)
        }
    }

    private func mutateConfig(_ cfg: inout EQConfiguration, address: AUParameterAddress, value: AUValue) {
        switch address {
        case AirEQAUParameterAddress.preampDB.rawValue: cfg.preampDB = value
        case AirEQAUParameterAddress.bypass.rawValue: cfg.isBypassed = value >= 0.5
        case AirEQAUParameterAddress.compEnabled.rawValue: cfg.dynamics.isCompressorEnabled = value >= 0.5
        case AirEQAUParameterAddress.compThreshold.rawValue: cfg.dynamics.thresholdDB = value
        case AirEQAUParameterAddress.compRatio.rawValue: cfg.dynamics.ratio = value
        case AirEQAUParameterAddress.compMakeup.rawValue: cfg.dynamics.makeupGainDB = value
        case AirEQAUParameterAddress.limiterEnabled.rawValue: cfg.dynamics.isLimiterEnabled = value >= 0.5
        case AirEQAUParameterAddress.limiterCeiling.rawValue: cfg.dynamics.limiterCeilingDB = value
        default:
            if address >= 100 {
                let bandIdx = Int((address - 100) / 10)
                let offset = (address - 100) % 10
                if cfg.bands.indices.contains(bandIdx) {
                    switch offset {
                    case 0: cfg.bands[bandIdx].frequency = value
                    case 1: cfg.bands[bandIdx].gain = value
                    case 2: cfg.bands[bandIdx].q = value
                    case 4: cfg.bands[bandIdx].isEnabled = value >= 0.5
                    default: break
                    }
                }
            }
        }
    }

    private func readConfig(_ cfg: EQConfiguration, address: AUParameterAddress) -> AUValue {
        switch address {
        case AirEQAUParameterAddress.preampDB.rawValue: return cfg.preampDB
        case AirEQAUParameterAddress.bypass.rawValue: return cfg.isBypassed ? 1 : 0
        case AirEQAUParameterAddress.compEnabled.rawValue: return cfg.dynamics.isCompressorEnabled ? 1 : 0
        case AirEQAUParameterAddress.compThreshold.rawValue: return cfg.dynamics.thresholdDB
        case AirEQAUParameterAddress.compRatio.rawValue: return cfg.dynamics.ratio
        case AirEQAUParameterAddress.compMakeup.rawValue: return cfg.dynamics.makeupGainDB
        case AirEQAUParameterAddress.limiterEnabled.rawValue: return cfg.dynamics.isLimiterEnabled ? 1 : 0
        case AirEQAUParameterAddress.limiterCeiling.rawValue: return cfg.dynamics.limiterCeilingDB
        default:
            if address >= 100 {
                let bandIdx = Int((address - 100) / 10)
                let offset = (address - 100) % 10
                if cfg.bands.indices.contains(bandIdx) {
                    switch offset {
                    case 0: return cfg.bands[bandIdx].frequency
                    case 1: return cfg.bands[bandIdx].gain
                    case 2: return cfg.bands[bandIdx].q
                    case 4: return cfg.bands[bandIdx].isEnabled ? 1 : 0
                    default: break
                    }
                }
            }
            return 0
        }
    }

    // MARK: - Real-Time Render Block

    public override var internalRenderBlock: AUInternalRenderBlock {
        let dsp = self.dspProcessor
        return { _, timestamp, frameCount, _, outputData, _, pullInputBlock in
            guard let pullInputBlock else { return kAudioUnitErr_NoConnection }
            var pullFlags = AudioUnitRenderActionFlags(rawValue: 0)
            let status = pullInputBlock(&pullFlags, timestamp, frameCount, 0, outputData)
            guard status == noErr else { return status }

            let abl = UnsafeMutableAudioBufferListPointer(outputData)
            guard abl.count >= 1,
                  let leftPtr = abl[0].mData?.assumingMemoryBound(to: Float.self) else {
                return noErr
            }
            let rightPtr: UnsafeMutablePointer<Float>
            if abl.count >= 2, let rPtr = abl[1].mData?.assumingMemoryBound(to: Float.self) {
                rightPtr = rPtr
            } else {
                rightPtr = leftPtr
            }

            dsp.process(left: leftPtr, right: rightPtr, frameCount: Int(frameCount))
            return noErr
        }
    }
}
