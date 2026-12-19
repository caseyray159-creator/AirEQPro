import Foundation
import UIKit
import CoreHaptics

/// Precision tactile feedback engine tuned for iPhone Air's Taptic Engine.
/// Provides crisp 0 dB center detents, band selection ticks, and A/B toggle clicks.
@MainActor
public final class HapticsManager {
    public static let shared = HapticsManager()

    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let rigidImpact = UIImpactFeedbackGenerator(style: .rigid)
    private let selectionFeedback = UISelectionFeedbackGenerator()
    private let notificationFeedback = UINotificationFeedbackGenerator()

    private var lastDetentStep: Int?
    private var chEngine: CHHapticEngine?

    private init() {
        prepare()
        setupCoreHaptics()
    }

    public func prepare() {
        lightImpact.prepare()
        mediumImpact.prepare()
        rigidImpact.prepare()
        selectionFeedback.prepare()
    }

    private func setupCoreHaptics() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            let engine = try CHHapticEngine()
            engine.isAutoShutdownEnabled = true
            try engine.start()
            self.chEngine = engine
        } catch {
            self.chEngine = nil
        }
    }

    /// Subtle detent feedback when dragging a slider across 0 dB or ±3 / ±6 / ±12 dB marks.
    public func gainDetentIfNeeded(for gainDB: Float) {
        let roundedHalf = Int((gainDB * 2.0).rounded())
        guard roundedHalf != lastDetentStep else { return }
        lastDetentStep = roundedHalf

        if abs(gainDB) < 0.25 {
            rigidImpact.impactOccurred(intensity: 0.9)
        } else if abs(gainDB.truncatingRemainder(dividingBy: 3.0)) < 0.2 {
            lightImpact.impactOccurred(intensity: 0.5)
        }
    }

    public func resetDetentTracking() {
        lastDetentStep = nil
    }

    public func bandSelected() {
        selectionFeedback.selectionChanged()
    }

    public func toggleClick() {
        mediumImpact.impactOccurred(intensity: 0.75)
    }

    public func presetApplied() {
        notificationFeedback.notificationOccurred(.success)
    }

    public func warning() {
        notificationFeedback.notificationOccurred(.warning)
    }

    /// Crisp custom transient tap for A/B compare switching.
    public func abSwitchPulse() {
        guard let engine = chEngine else {
            rigidImpact.impactOccurred(intensity: 0.85)
            return
        }
        let intensity = CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.85)
        let sharpness = CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.9)
        let event = CHHapticEvent(eventType: .hapticTransient, parameters: [intensity, sharpness], relativeTime: 0)
        do {
            let pattern = try CHHapticPattern(events: [event], parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try engine.start()
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            rigidImpact.impactOccurred(intensity: 0.85)
        }
    }
}
