import CoreAudioKit
import SwiftUI
import UIKit

/// AUv3 View Controller factory hosted inside iOS DAWs (GarageBand, AUM, Cubasis, Loopy Pro).
/// Shares presets via App Group (`group.com.aireqpro.shared`) and drives `AirEQAudioUnit` live.
public final class AudioUnitViewController: AUViewController, AUAudioUnitFactory {
    private var audioUnit: AirEQAudioUnit?
    private let store = EQStateStore()
    private var hostingController: UIHostingController<AUv3PluginRootView>?

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.031, green: 0.039, blue: 0.063, alpha: 1.0)
        embedSwiftUIViewIfNeeded()
    }

    public nonisolated func createAudioUnit(with componentDescription: AudioComponentDescription) throws -> AUAudioUnit {
        nonisolated(unsafe) let unit = try AirEQAudioUnit(componentDescription: componentDescription, options: [])
        Task { @MainActor in
            self.audioUnit = unit
            self.store.onConfigurationChanged = { [weak unit] newConfig in
                unit?.applyConfiguration(newConfig)
            }
            unit.applyConfiguration(self.store.configuration)
        }
        return unit
    }

    @MainActor
    private func embedSwiftUIViewIfNeeded() {
        guard hostingController == nil else { return }
        let rootView = AUv3PluginRootView(store: store)
        let host = UIHostingController(rootView: rootView)
        host.view.backgroundColor = .clear
        addChild(host)
        view.addSubview(host.view)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        host.didMove(toParent: self)
        self.hostingController = host
    }
}

/// Compact AUv3 Studio Interface optimized for DAW plugin windows on iPhone Air.
public struct AUv3PluginRootView: View {
    @Bindable var store: EQStateStore
    @State private var showPresets = false

    public var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text("AIR EQ PRO • AUv3")
                    .font(.system(size: 12, weight: .black, design: .monospaced))
                    .foregroundStyle(AirEQTheme.accentCyan)
                Spacer()
                Button(store.activePresetName) { showPresets = true }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(AirEQTheme.surfaceElevated, in: Capsule())

                Button(store.activeSlot.rawValue) { store.toggleABSlot() }
                    .font(.system(size: 11, weight: .heavy, design: .monospaced))
                    .foregroundStyle(.black)
                    .frame(width: 26, height: 24)
                    .background(AirEQTheme.accentCyan, in: RoundedRectangle(cornerRadius: 6))

                Button(store.configuration.isBypassed ? "BYP" : "ON") { store.toggleBypass() }
                    .font(.system(size: 10, weight: .heavy, design: .monospaced))
                    .foregroundStyle(store.configuration.isBypassed ? AirEQTheme.accentAmber : .black)
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(store.configuration.isBypassed ? AirEQTheme.accentAmber.opacity(0.2) : AirEQTheme.accentGreen)
                    )
            }

            ParametricEQGraphView(store: store, meterSnapshot: .silent)
                .frame(minHeight: 160, maxHeight: .infinity)

            BandInspectorBar(store: store)
        }
        .padding(10)
        .background(AirEQTheme.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showPresets) {
            PresetManagerSheet(store: store)
                .preferredColorScheme(.dark)
        }
    }
}
