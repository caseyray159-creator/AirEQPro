import SwiftUI
import UIKit
import CarPlay

@main
struct AirEQProApp: App {
    @UIApplicationDelegateAdaptor(AirEQAppDelegate.self) private var appDelegate
    private let coordinator = AppCoordinator.shared

    var body: some Scene {
        WindowGroup {
            MainStudioView(
                store: coordinator.store,
                audioEngine: coordinator.audioEngine
            )
        }
    }
}

/// Bridges UIKit multi-scene lifecycle so CarPlay (`CPTemplateApplicationScene`) connects
/// cleanly alongside the main SwiftUI `WindowGroup` scene on iPhone Air.
final class AirEQAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        if connectingSceneSession.role == .carTemplateApplication {
            let config = UISceneConfiguration(
                name: "CarPlayScene",
                sessionRole: connectingSceneSession.role
            )
            config.delegateClass = CarPlaySceneDelegate.self
            return config
        }

        let config = UISceneConfiguration(
            name: "Default Configuration",
            sessionRole: connectingSceneSession.role
        )
        return config
    }
}
