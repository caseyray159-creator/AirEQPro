import Foundation
import AVFoundation
import AudioToolbox
import MediaPlayer
import UIKit
import Observation
import os

/// Master native `AVAudioEngine` DSP & Playback Controller for AirEQ Pro.
///
/// Signal Chain:
/// [AudioPlayerNode + CalibrationSourceNode] -> PreampMixer -> Pre-EQ Tap ->
/// 10-Band AVAudioUnitEQ -> Apple DynamicsProcessor -> Apple PeakLimiter ->
/// OutputMixer (Post-EQ FFT & LUFS Tap) -> MainMixerNode -> CarPlay / Speaker / DAC
@MainActor
@Observable
public final class AirEQAudioEngine {
    // MARK: - Observable State

    public private(set) var isPlaying: Bool = false
    public private(set) var currentTrack: AudioTrack?
    public private(set) var library: [AudioTrack] = []
    public private(set) var currentTime: TimeInterval = 0
    public private(set) var duration: TimeInterval = 0
    public private(set) var testSignalMode: TestSignalMode = .off

    public private(set) var activeOutputRouteName: String = "iPhone Speaker"
    public private(set) var isCarPlayAudioConnected: Bool = false
    public private(set) var sampleRateHz: Double = 48_000.0
    public private(set) var engineErrorMessage: String?

    public private(set) var meterSnapshot: AudioMeterSnapshot = .silent

    // MARK: - AVAudioEngine Graph

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private var sourceNode: AVAudioSourceNode?
    private let preampMixer = AVAudioMixerNode()
    private let eqNode = AVAudioUnitEQ(numberOfBands: 10)
    private let compressorNode: AVAudioUnitEffect
    private let limiterNode: AVAudioUnitEffect
    private let outputMixer = AVAudioMixerNode()

    private let signalGenerator = TestSignalGenerator()
    private let analyzer = SpectrumAndLUFSAnalyzer()
    private let meterLock = OSAllocatedUnfairLock(initialState: AudioMeterSnapshot.silent)

    private var audioFile: AVAudioFile?
    private var seekFrameOffset: AVAudioFramePosition = 0
    private var playbackTimer: Timer?
    private var meterTimer: Timer?
    private var activeConfig: EQConfiguration = .flat

    // MARK: - Initialization

    public init() {
        let compDesc = AudioComponentDescription(
            componentType: kAudioUnitType_Effect,
            componentSubType: kAudioUnitSubType_DynamicsProcessor,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        let limDesc = AudioComponentDescription(
            componentType: kAudioUnitType_Effect,
            componentSubType: kAudioUnitSubType_PeakLimiter,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )

        self.compressorNode = AVAudioUnitEffect(audioComponentDescription: compDesc)
        self.limiterNode = AVAudioUnitEffect(audioComponentDescription: limDesc)

        configureAudioSession()
        buildAudioGraph()
        setupNotifications()
        setupRemoteCommandCenter()
        loadSavedLibrary()
        startMeterPolling()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Audio Session & Graph Setup

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, policy: .longFormAudio, options: [])
            try session.setPreferredSampleRate(48_000.0)
            try session.setPreferredIOBufferDuration(0.0053) // ~256 frames @ 48 kHz for crisp responsiveness
            try session.setActive(true)
            sampleRateHz = session.sampleRate > 0 ? session.sampleRate : 48_000.0
            updateOutputRouteInfo()
        } catch {
            engineErrorMessage = "Audio session error: \(error.localizedDescription)"
        }
    }

    private func buildAudioGraph() {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRateHz, channels: 2)!
        signalGenerator.setSampleRate(sampleRateHz)

        let generator = self.signalGenerator
        let srcNode = Self.makeSourceNode(format: format, generator: generator)











        self.sourceNode = srcNode

        engine.attach(playerNode)
        engine.attach(srcNode)
        engine.attach(preampMixer)
        engine.attach(eqNode)
        engine.attach(compressorNode)
        engine.attach(limiterNode)
        engine.attach(outputMixer)

        engine.connect(playerNode, to: preampMixer, format: format)
        engine.connect(srcNode, to: preampMixer, format: format)
        engine.connect(preampMixer, to: eqNode, format: format)
        engine.connect(eqNode, to: compressorNode, format: format)
        engine.connect(compressorNode, to: limiterNode, format: format)
        engine.connect(limiterNode, to: outputMixer, format: format)
        engine.connect(outputMixer, to: engine.mainMixerNode, format: format)

        installAnalysisTaps(format: format)
        applyConfiguration(activeConfig)
        startEngineIfNeeded()
    }

    private func installAnalysisTaps(format: AVAudioFormat) {
        let analyzerRef = self.analyzer
        let lockRef = self.meterLock
        let compAU = self.compressorNode.audioUnit

        preampMixer.removeTap(onBus: 0)
        preampMixer.installTap(onBus: 0, bufferSize: 2048, format: format) { buffer, _ in
            analyzerRef.analyzePreEQ(buffer: buffer)
        }

        outputMixer.removeTap(onBus: 0)
        outputMixer.installTap(onBus: 0, bufferSize: 2048, format: format) { buffer, _ in
            var compGR: AudioUnitParameterValue = 0
            AudioUnitGetParameter(
                compAU,
                kDynamicsProcessorParam_CompressionAmount,
                kAudioUnitScope_Global,
                0,
                &compGR
            )
            let snapshot = analyzerRef.analyzePostEQ(buffer: buffer, gainReductionDB: abs(compGR))
            lockRef.withLock { state in
                state = snapshot
            }
        }
    }

    public func startEngineIfNeeded() {
        guard !engine.isRunning else { return }
        do {
            engine.prepare()
            try engine.start()
            engineErrorMessage = nil
        } catch {
            engineErrorMessage = "Audio engine failed to start: \(error.localizedDescription)"
        }
    }

    // MARK: - Real-Time DSP Parameter Application

    public func applyConfiguration(_ config: EQConfiguration) {
        self.activeConfig = config

        // 1. Preamp & Bypass Staging
        if config.isBypassed {
            preampMixer.outputVolume = 1.0
            eqNode.bypass = true
            compressorNode.bypass = true
            limiterNode.bypass = true
            return
        }

        let linearPreamp = powf(10.0, config.effectivePreampDB / 20.0)
        preampMixer.outputVolume = min(max(linearPreamp, 0.05), 8.0)

        // 2. 10-Band Parametric / Graphic EQ
        eqNode.bypass = false
        eqNode.globalGain = 0.0

        for i in 0..<min(config.bands.count, eqNode.bands.count) {
            let model = config.bands[i]
            let auBand = eqNode.bands[i]
            auBand.filterType = model.filterType.avFilterType
            auBand.frequency = model.frequency
            auBand.gain = model.gain
            auBand.bandwidth = model.bandwidthOctaves
            auBand.bypass = !model.isEnabled
        }

        // 3. Dynamics Compressor (Apple DynamicsProcessor)
        let dyn = config.dynamics
        compressorNode.bypass = !dyn.isCompressorEnabled
        if dyn.isCompressorEnabled {
            let au = compressorNode.audioUnit
            AudioUnitSetParameter(au, kDynamicsProcessorParam_Threshold, kAudioUnitScope_Global, 0, dyn.thresholdDB, 0)
            // Apple DynamicsProcessor maps headroom inversely to compression steepness
            let mappedHeadroom = min(max(40.0 / max(dyn.ratio, 1.0), 0.1), 40.0)
            AudioUnitSetParameter(au, kDynamicsProcessorParam_HeadRoom, kAudioUnitScope_Global, 0, mappedHeadroom, 0)
            AudioUnitSetParameter(au, kDynamicsProcessorParam_AttackTime, kAudioUnitScope_Global, 0, max(0.0001, dyn.attackMs / 1000.0), 0)
            AudioUnitSetParameter(au, kDynamicsProcessorParam_ReleaseTime, kAudioUnitScope_Global, 0, max(0.01, dyn.releaseMs / 1000.0), 0)
            AudioUnitSetParameter(au, kDynamicsProcessorParam_OverallGain, kAudioUnitScope_Global, 0, dyn.makeupGainDB, 0)
        }

        // 4. True-Peak Limiter (CarPlay Clip Protection)
        limiterNode.bypass = !dyn.isLimiterEnabled
        if dyn.isLimiterEnabled {
            let au = limiterNode.audioUnit
            // PreGain trims into the 0 dBFS limiter ceiling cleanly
            let ceilingTrim = max(-6.0, min(0.0, dyn.limiterCeilingDB))
            AudioUnitSetParameter(au, kLimiterParam_AttackTime, kAudioUnitScope_Global, 0, 0.001, 0)
            AudioUnitSetParameter(au, kLimiterParam_DecayTime, kAudioUnitScope_Global, 0, min(0.06, max(0.005, dyn.limiterReleaseMs / 1000.0)), 0)
            AudioUnitSetParameter(au, kLimiterParam_PreGain, kAudioUnitScope_Global, 0, ceilingTrim, 0)
            outputMixer.outputVolume = powf(10.0, ceilingTrim / 20.0)
        } else {
            outputMixer.outputVolume = 1.0
        }
    }

    // MARK: - Calibration Test Signal

    public func setTestSignal(_ mode: TestSignalMode) {
        testSignalMode = mode
        signalGenerator.setMode(mode)
        if mode != .off {
            startEngineIfNeeded()
        }
    }

    // MARK: - Audio Library & Playback

    private var libraryDirectoryURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = docs.appendingPathComponent("AirEQ_Library", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public func loadSavedLibrary() {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: libraryDirectoryURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return }

        let supported = Set(["mp3", "m4a", "wav", "flac", "aiff", "aif", "aac", "caf"])
        let audioURLs = urls
            .filter { supported.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }

        Task {
            var tracks: [AudioTrack] = []
            for url in audioURLs {
                tracks.append(await buildTrackMetadata(from: url))
            }
            self.library = tracks
        }
    }

    public func importAudioFiles(urls: [URL]) async {
        var imported: [AudioTrack] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }

            let dest = libraryDirectoryURL.appendingPathComponent(url.lastPathComponent)
            do {
                if FileManager.default.fileExists(atPath: dest.path) {
                    try FileManager.default.removeItem(at: dest)
                }
                try FileManager.default.copyItem(at: url, to: dest)
                let track = await buildTrackMetadata(from: dest)
                imported.append(track)
            } catch {
                engineErrorMessage = "Could not import \(url.lastPathComponent): \(error.localizedDescription)"
            }
        }

        if !imported.isEmpty {
            loadSavedLibrary()
            if currentTrack == nil, let first = imported.first {
                playTrack(first)
            }
        }
    }

    private func buildTrackMetadata(from url: URL) async -> AudioTrack {
        let asset = AVURLAsset(url: url)
        var title = url.deletingPathExtension().lastPathComponent
        var artist = "Local Library"
        var album = ""
        var artworkData: Data?
        var durationSeconds: TimeInterval = 0

        if let dur = try? await asset.load(.duration) {
            durationSeconds = dur.seconds.isFinite ? dur.seconds : 0
        }

        let metadata = asset.commonMetadata; if !metadata.isEmpty {
            for item in metadata {
                guard let key = item.commonKey else { continue }
                switch key {
                case .commonKeyTitle:
                    if let val = try? await item.load(.stringValue), !val.isEmpty { title = val }
                case .commonKeyArtist:
                    if let val = try? await item.load(.stringValue), !val.isEmpty { artist = val }
                case .commonKeyAlbumName:
                    if let val = try? await item.load(.stringValue), !val.isEmpty { album = val }
                case .commonKeyArtwork:
                    artworkData = try? await item.load(.dataValue)
                default:
                    break
                }
            }
        }

        return AudioTrack(
            url: url,
            title: title,
            artist: artist,
            album: album,
            duration: durationSeconds,
            artworkData: artworkData
        )
    }

    public func playTrack(_ track: AudioTrack) {
        startEngineIfNeeded()
        do {
            let file = try AVAudioFile(forReading: track.url)
            playerNode.stop()
            self.audioFile = file
            self.currentTrack = track
            self.duration = Double(file.length) / file.processingFormat.sampleRate
            self.seekFrameOffset = 0
            self.currentTime = 0

            // Reconnect playerNode using file format so sample-rate conversion happens seamlessly in preampMixer
            engine.disconnectNodeOutput(playerNode)
            engine.connect(playerNode, to: preampMixer, format: file.processingFormat)

            scheduleFromCurrentOffset(file: file)
            playerNode.play()
            isPlaying = true
            startPlaybackTimer()
            updateNowPlayingInfo()
        } catch {
            engineErrorMessage = "Playback failed: \(error.localizedDescription)"
        }
    }

    public func togglePlayPause() {
        if isPlaying {
            playerNode.pause()
            isPlaying = false
            updateNowPlayingInfo()
        } else if audioFile != nil {
            startEngineIfNeeded()
            playerNode.play()
            isPlaying = true
            startPlaybackTimer()
            updateNowPlayingInfo()
        } else if let first = library.first {
            playTrack(first)
        }
    }

    public func seek(to time: TimeInterval) {
        guard let file = audioFile else { return }
        let clamped = min(max(time, 0), duration)
        let targetFrame = AVAudioFramePosition(clamped * file.processingFormat.sampleRate)
        let wasPlaying = isPlaying

        playerNode.stop()
        seekFrameOffset = targetFrame
        currentTime = clamped
        scheduleFromCurrentOffset(file: file)

        if wasPlaying {
            playerNode.play()
            isPlaying = true
        }
        updateNowPlayingInfo()
    }

    public func playNextTrack() {
        guard !library.isEmpty else { return }
        if let current = currentTrack, let idx = library.firstIndex(of: current) {
            let nextIdx = (idx + 1) % library.count
            playTrack(library[nextIdx])
        } else if let first = library.first {
            playTrack(first)
        }
    }

    public func playPreviousTrack() {
        guard !library.isEmpty else { return }
        if currentTime > 3.0 {
            seek(to: 0)
            return
        }
        if let current = currentTrack, let idx = library.firstIndex(of: current) {
            let prevIdx = (idx - 1 + library.count) % library.count
            playTrack(library[prevIdx])
        }
    }

    private func scheduleFromCurrentOffset(file: AVAudioFile) {
        let remaining = AVAudioFrameCount(max(0, file.length - seekFrameOffset))
        guard remaining > 0 else { return }
        playerNode.scheduleSegment(
            file,
            startingFrame: seekFrameOffset,
            frameCount: remaining,
            at: nil,
            completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isPlaying else { return }
                if self.currentTime >= self.duration - 0.35 {
                    self.playNextTrack()
                }
            }
        }
    }

    // MARK: - Timers & Metering

    private func startPlaybackTimer() {
        playbackTimer?.invalidate()
        playbackTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshPlaybackProgress()
            }
        }
    }

    private func refreshPlaybackProgress() {
        guard isPlaying,
              let file = audioFile,
              let nodeTime = playerNode.lastRenderTime,
              let playerTime = playerNode.playerTime(forNodeTime: nodeTime) else {
            return
        }
        let sampleRate = file.processingFormat.sampleRate
        let elapsed = Double(seekFrameOffset + playerTime.sampleTime) / sampleRate
        currentTime = min(max(elapsed, 0), duration)
    }

    private func startMeterPolling() {
        meterTimer?.invalidate()
        // 60 Hz UI refresh from lock-protected real-time FFT / LUFS snapshot
        meterTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.meterSnapshot = self.meterLock.withLock { $0 }
            }
        }
    }

    // MARK: - Route Detection, Interruptions & CarPlay Remote Controls

    private func setupNotifications() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.updateOutputRouteInfo()
            }
        }

        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let info = notification.userInfo,
                  let typeVal = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeVal) else { return }
            let optionsVal = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsVal)

            Task { @MainActor in
                guard let self else { return }
                switch type {
                case .began:
                    if self.isPlaying {
                        self.playerNode.pause()
                        self.isPlaying = false
                    }
                case .ended:
                    if options.contains(.shouldResume) {
                        self.startEngineIfNeeded()
                        self.playerNode.play()
                        self.isPlaying = true
                    }
                @unknown default:
                    break
                }
            }
        }
    }

    public func updateOutputRouteInfo() {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        guard let first = outputs.first else {
            activeOutputRouteName = "iPhone Air"
            isCarPlayAudioConnected = false
            return
        }
        activeOutputRouteName = first.portName
        isCarPlayAudioConnected = (first.portType == .carAudio)
    }

    private func setupRemoteCommandCenter() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if self?.isPlaying == false { self?.togglePlayPause() }
            }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if self?.isPlaying == true { self?.togglePlayPause() }
            }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playNextTrack() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playPreviousTrack() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: posEvent.positionTime) }
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        guard let track = currentTrack else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let data = track.artworkData, let image = UIImage(data: data) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    nonisolated private static func makeSourceNode(format: AVAudioFormat, generator: TestSignalGenerator) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let ablPointer = UnsafeMutableAudioBufferListPointer(audioBufferList)
            for frame in 0..<Int(frameCount) {
                let sample = generator.nextSample()
                for buf in ablPointer {
                    if let data = buf.mData?.assumingMemoryBound(to: Float.self) {
                        data[frame] = sample
                    }
                }
            }
            return noErr
        }
    }
}