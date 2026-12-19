import Foundation

/// Singleton coordinator shared between the iPhone Air SwiftUI scene and CarPlay dashboard scene.
@MainActor
public final class AppCoordinator {
    public static let shared = AppCoordinator()

    public let store: EQStateStore
    public let audioEngine: AirEQAudioEngine

    private init() {
        let stateStore = EQStateStore()
        let engine = AirEQAudioEngine()

        self.store = stateStore
        self.audioEngine = engine

        stateStore.onConfigurationChanged = { [weak engine] newConfig in
            engine?.applyConfiguration(newConfig)
        }
        engine.applyConfiguration(stateStore.configuration)
    }
}
