import Foundation
import Observation

/// Central state store for AirEQ Pro managing live EQ config, A/B compare slots,
/// Undo/Redo history, and shared App Group preset persistence (Standalone + CarPlay + AUv3).
@MainActor
@Observable
public final class EQStateStore {
    public static let appGroupID = "group.com.aireqpro.shared"
    private static let customPresetsKey = "AirEQPro.CustomPresets.v1"
    private static let activeConfigKey = "AirEQPro.ActiveConfig.v1"
    private static let activePresetNameKey = "AirEQPro.ActivePresetName.v1"

    // MARK: - Published State

    public var configuration: EQConfiguration {
        didSet {
            if configuration != oldValue {
                syncSlotFromActiveConfig()
                persistActiveConfiguration()
                onConfigurationChanged?(configuration)
            }
        }
    }

    public var selectedBandIndex: Int = 0
    public var viewMode: EQViewMode = .parametric
    public private(set) var activeSlot: ABSlot = .slotA
    public private(set) var activePresetName: String = "CarPlay Cabin Flat"
    public private(set) var customPresets: [EQPreset] = []

    public var showPreEQSpectrum: Bool = true
    public var showPeakHold: Bool = true

    // A/B Slots
    private var slotAConfig: EQConfiguration
    private var slotBConfig: EQConfiguration

    // Undo / Redo Stacks
    private var undoStack: [EQConfiguration] = []
    private var redoStack: [EQConfiguration] = []
    private let maxUndoDepth = 40
    private var isDraggingGesture = false

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public var allPresets: [EQPreset] {
        FactoryPresets.all + customPresets
    }

    public var carPlayPresets: [EQPreset] {
        allPresets.filter { $0.category == .carPlay || $0.category == .custom }
    }

    /// Callback invoked whenever DSP settings change so `AirEQAudioEngine` updates instantaneously.
    public var onConfigurationChanged: ((EQConfiguration) -> Void)?

    private let defaults: UserDefaults

    public init(defaults: UserDefaults? = nil) {
        let resolvedDefaults = defaults
            ?? UserDefaults(suiteName: Self.appGroupID)
            ?? UserDefaults.standard
        self.defaults = resolvedDefaults

        let initialConfig = Self.loadActiveConfig(from: resolvedDefaults)
            ?? FactoryPresets.all.first?.configuration
            ?? .flat
        self.configuration = initialConfig
        self.slotAConfig = initialConfig
        self.slotBConfig = .flat
        self.activePresetName = resolvedDefaults.string(forKey: Self.activePresetNameKey) ?? "CarPlay Cabin Flat"
        self.customPresets = Self.loadCustomPresets(from: resolvedDefaults)
    }

    // MARK: - Selected Band Convenience

    public var selectedBand: EQBand {
        get {
            guard configuration.bands.indices.contains(selectedBandIndex) else {
                return EQBand.flatDefaultBands[0]
            }
            return configuration.bands[selectedBandIndex]
        }
        set {
            guard configuration.bands.indices.contains(selectedBandIndex) else { return }
            configuration.bands[selectedBandIndex] = newValue
        }
    }

    // MARK: - Edit Lifecycle & Undo/Redo

    public func beginContinuousEdit() {
        guard !isDraggingGesture else { return }
        isDraggingGesture = true
        pushUndoSnapshot(configuration)
    }

    public func endContinuousEdit() {
        isDraggingGesture = false
    }

    public func mutateWithUndo(_ mutation: (inout EQConfiguration) -> Void) {
        pushUndoSnapshot(configuration)
        var copy = configuration
        mutation(&copy)
        configuration = copy
    }

    public func updateBand(
        index: Int,
        frequency: Float? = nil,
        gain: Float? = nil,
        q: Float? = nil,
        filterType: EQFilterType? = nil,
        isEnabled: Bool? = nil,
        recordUndo: Bool = false
    ) {
        guard configuration.bands.indices.contains(index) else { return }
        if recordUndo { pushUndoSnapshot(configuration) }

        var copy = configuration
        var band = copy.bands[index]
        if let frequency { band.frequency = min(max(frequency, EQBand.minFrequency), EQBand.maxFrequency) }
        if let gain { band.gain = min(max(gain, EQBand.minGainDB), EQBand.maxGainDB) }
        if let q { band.q = min(max(q, EQBand.minQ), EQBand.maxQ) }
        if let filterType { band.filterType = filterType }
        if let isEnabled { band.isEnabled = isEnabled }
        copy.bands[index] = band
        configuration = copy
        activePresetName = "Custom (Modified)"
    }

    public func resetSelectedBand() {
        guard configuration.bands.indices.contains(selectedBandIndex) else { return }
        mutateWithUndo { config in
            let defaultBand = EQBand.flatDefaultBands[selectedBandIndex]
            config.bands[selectedBandIndex] = defaultBand
        }
        HapticsManager.shared.toggleClick()
    }

    public func flattenAllBands() {
        mutateWithUndo { config in
            config.bands = EQBand.flatDefaultBands
            config.preampDB = 0.0
        }
        activePresetName = "Studio Flat"
        HapticsManager.shared.toggleClick()
    }

    public func toggleBypass() {
        mutateWithUndo { config in
            config.isBypassed.toggle()
        }
        HapticsManager.shared.toggleClick()
    }

    public func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(configuration)
        configuration = previous
        HapticsManager.shared.toggleClick()
    }

    public func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(configuration)
        configuration = next
        HapticsManager.shared.toggleClick()
    }

    private func pushUndoSnapshot(_ snapshot: EQConfiguration) {
        if undoStack.last == snapshot { return }
        undoStack.append(snapshot)
        if undoStack.count > maxUndoDepth {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }

    // MARK: - A/B Comparison

    public func selectSlot(_ slot: ABSlot) {
        guard slot != activeSlot else { return }
        if activeSlot == .slotA {
            slotAConfig = configuration
        } else {
            slotBConfig = configuration
        }
        activeSlot = slot
        configuration = (slot == .slotA) ? slotAConfig : slotBConfig
        HapticsManager.shared.abSwitchPulse()
    }

    public func toggleABSlot() {
        selectSlot(activeSlot == .slotA ? .slotB : .slotA)
    }

    public func copyCurrentSlotToOther() {
        if activeSlot == .slotA {
            slotBConfig = configuration
        } else {
            slotAConfig = configuration
        }
        HapticsManager.shared.presetApplied()
    }

    private func syncSlotFromActiveConfig() {
        if activeSlot == .slotA {
            slotAConfig = configuration
        } else {
            slotBConfig = configuration
        }
    }

    // MARK: - Preset Management & JSON Import/Export

    public func applyPreset(_ preset: EQPreset) {
        mutateWithUndo { config in
            config = preset.configuration
        }
        activePresetName = preset.name
        defaults.set(preset.name, forKey: Self.activePresetNameKey)
        HapticsManager.shared.presetApplied()
    }

    public func saveCustomPreset(name: String, notes: String = "") {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let newPreset = EQPreset(
            name: trimmed,
            category: .custom,
            notes: notes,
            configuration: configuration,
            isFactory: false
        )
        customPresets.insert(newPreset, at: 0)
        activePresetName = trimmed
        persistCustomPresets()
        defaults.set(trimmed, forKey: Self.activePresetNameKey)
        HapticsManager.shared.presetApplied()
    }

    public func deleteCustomPreset(_ preset: EQPreset) {
        customPresets.removeAll { $0.id == preset.id }
        persistCustomPresets()
    }

    public func exportPresetsJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let payload = customPresets.isEmpty ? [
            EQPreset(name: activePresetName, category: .custom, notes: "Exported from AirEQ Pro", configuration: configuration)
        ] : customPresets
        return try encoder.encode(payload)
    }

    public func importPresetsJSON(_ data: Data) throws -> Int {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded: [EQPreset]
        if let list = try? decoder.decode([EQPreset].self, from: data) {
            decoded = list
        } else {
            let single = try decoder.decode(EQPreset.self, from: data)
            decoded = [single]
        }

        var importedCount = 0
        for var preset in decoded {
            preset.isFactory = false
            if !customPresets.contains(where: { $0.id == preset.id }) {
                customPresets.insert(preset, at: 0)
                importedCount += 1
            }
        }
        if importedCount > 0 {
            persistCustomPresets()
            HapticsManager.shared.presetApplied()
        }
        return importedCount
    }

    // MARK: - Persistence Helpers

    private func persistCustomPresets() {
        let encoder = JSONEncoder()
        if let data = try? encoder.encode(customPresets) {
            defaults.set(data, forKey: Self.customPresetsKey)
        }
    }

    private func persistActiveConfiguration() {
        let encoder = JSONEncoder()
        if let data = try? encoder.encode(configuration) {
            defaults.set(data, forKey: Self.activeConfigKey)
        }
    }

    private static func loadCustomPresets(from defaults: UserDefaults) -> [EQPreset] {
        guard let data = defaults.data(forKey: customPresetsKey),
              let presets = try? JSONDecoder().decode([EQPreset].self, from: data) else {
            return []
        }
        return presets
    }

    private static func loadActiveConfig(from defaults: UserDefaults) -> EQConfiguration? {
        guard let data = defaults.data(forKey: activeConfigKey),
              let config = try? JSONDecoder().decode(EQConfiguration.self, from: data) else {
            return nil
        }
        return config
    }
}
