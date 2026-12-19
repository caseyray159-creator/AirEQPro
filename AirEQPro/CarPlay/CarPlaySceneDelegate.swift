import Foundation
import CarPlay
import UIKit

/// Native Apple CarPlay Audio Scene for AirEQ Pro.
/// Provides driver-safe head-unit access to CarPlay Cabin EQ Presets, A/B Compare,
/// Master Bypass, Local Lossless Library playback, and Now Playing quick controls.
@MainActor
public final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?
    private let coordinator = AppCoordinator.shared

    private var presetsTemplate: CPListTemplate?
    private var libraryTemplate: CPListTemplate?

    public func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        self.interfaceController = interfaceController

        let presetsTab = buildPresetsTemplate()
        let libraryTab = buildLibraryTemplate()
        let nowPlayingTab = CPNowPlayingTemplate.shared

        self.presetsTemplate = presetsTab
        self.libraryTemplate = libraryTab
        configureNowPlayingButtons(for: nowPlayingTab)

        let tabBar = CPTabBarTemplate(templates: [presetsTab, libraryTab, nowPlayingTab])
        interfaceController.setRootTemplate(tabBar, animated: true, completion: nil)
    }

    public func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        self.interfaceController = nil
        self.presetsTemplate = nil
        self.libraryTemplate = nil
    }

    // MARK: - Presets & Quick Controls Tab

    private func buildPresetsTemplate() -> CPListTemplate {
        let template = CPListTemplate(title: "AirEQ Presets", sections: makePresetSections())
        template.tabTitle = "EQ"
        template.tabImage = UIImage(systemName: "slider.horizontal.3")
        return template
    }

    private func makePresetSections() -> [CPListSection] {
        let store = coordinator.store
        let engine = coordinator.audioEngine

        // Section 1: Driver-Safe Quick Toggles
        let bypassItem = CPListItem(
            text: store.configuration.isBypassed ? "EQ Bypassed (Tap to Enable)" : "EQ Active (Tap to Bypass)",
            detailText: "Active Preset: \(store.activePresetName)",
            image: UIImage(systemName: store.configuration.isBypassed ? "power.circle" : "power.circle.fill")
        )
        bypassItem.handler = { [weak self] _, completion in
            Task { @MainActor in
                self?.coordinator.store.toggleBypass()
                self?.refreshTemplates()
                completion()
            }
        }

        let abItem = CPListItem(
            text: "A/B Compare — Active Slot \(store.activeSlot.rawValue)",
            detailText: "Tap to switch between Slot A and Slot B",
            image: UIImage(systemName: "arrow.left.arrow.right.circle.fill")
        )
        abItem.handler = { [weak self] _, completion in
            Task { @MainActor in
                self?.coordinator.store.toggleABSlot()
                self?.refreshTemplates()
                completion()
            }
        }

        let pinkNoiseOn = (engine.testSignalMode == .pinkNoise)
        let calItem = CPListItem(
            text: pinkNoiseOn ? "Stop Cabin Pink Noise" : "Cabin Calibration: Pink Noise",
            detailText: "Test speaker balance & door resonance",
            image: UIImage(systemName: pinkNoiseOn ? "stop.circle.fill" : "waveform")
        )
        calItem.handler = { [weak self] _, completion in
            Task { @MainActor in
                guard let self else { completion(); return }
                let next: TestSignalMode = (self.coordinator.audioEngine.testSignalMode == .pinkNoise) ? .off : .pinkNoise
                self.coordinator.audioEngine.setTestSignal(next)
                self.refreshTemplates()
                completion()
            }
        }

        let controlsSection = CPListSection(items: [bypassItem, abItem, calItem], header: "Quick Controls", sectionIndexTitle: nil)

        // Section 2: CarPlay Cabin & Custom Presets
        let presetItems: [CPListItem] = store.carPlayPresets.map { preset in
            let isSelected = (store.activePresetName == preset.name)
            let item = CPListItem(
                text: preset.name,
                detailText: preset.notes.isEmpty ? preset.category.rawValue : preset.notes,
                image: UIImage(systemName: isSelected ? "checkmark.circle.fill" : preset.category.symbolName)
            )
            item.handler = { [weak self] _, completion in
                Task { @MainActor in
                    self?.coordinator.store.applyPreset(preset)
                    self?.refreshTemplates()
                    completion()
                }
            }
            return item
        }

        let presetsSection = CPListSection(items: presetItems, header: "CarPlay & Custom Presets", sectionIndexTitle: nil)
        return [controlsSection, presetsSection]
    }

    // MARK: - Local Audio Library Tab

    private func buildLibraryTemplate() -> CPListTemplate {
        let template = CPListTemplate(title: "Library", sections: makeLibrarySections())
        template.tabTitle = "Library"
        template.tabImage = UIImage(systemName: "music.note.list")
        return template
    }

    private func makeLibrarySections() -> [CPListSection] {
        let engine = coordinator.audioEngine

        if engine.library.isEmpty {
            let emptyItem = CPListItem(
                text: "No Local Tracks Imported",
                detailText: "Import FLAC, WAV, or MP3 files on your iPhone Air"
            )
            return [CPListSection(items: [emptyItem])]
        }

        let items: [CPListItem] = engine.library.map { track in
            let item = CPListItem(
                text: track.title,
                detailText: "\(track.artist) • \(track.formattedDuration)",
                image: track.artworkData.flatMap(UIImage.init(data:)) ?? UIImage(systemName: "music.note")
            )
            item.isPlaying = (engine.currentTrack?.id == track.id && engine.isPlaying)
            item.handler = { [weak self] _, completion in
                Task { @MainActor in
                    self?.coordinator.audioEngine.playTrack(track)
                    self?.refreshTemplates()
                    self?.interfaceController?.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
                    completion()
                }
            }
            return item
        }

        return [CPListSection(items: items, header: "AirEQ Local Library", sectionIndexTitle: nil)]
    }

    // MARK: - Now Playing Quick Buttons

    private func configureNowPlayingButtons(for template: CPNowPlayingTemplate) {
        let bypassIcon = UIImage(systemName: "power") ?? UIImage()
        let bypassButton = CPNowPlayingImageButton(image: bypassIcon) { [weak self] _ in
            Task { @MainActor in
                self?.coordinator.store.toggleBypass()
                self?.refreshTemplates()
            }
        }

        let abIcon = UIImage(systemName: "arrow.left.arrow.right") ?? UIImage()
        let abButton = CPNowPlayingImageButton(image: abIcon) { [weak self] _ in
            Task { @MainActor in
                self?.coordinator.store.toggleABSlot()
                self?.refreshTemplates()
            }
        }

        template.updateNowPlayingButtons([bypassButton, abButton])
        template.isUpNextButtonEnabled = false
        template.isAlbumArtistButtonEnabled = false
    }

    private func refreshTemplates() {
        presetsTemplate?.updateSections(makePresetSections())
        libraryTemplate?.updateSections(makeLibrarySections())
    }
}
