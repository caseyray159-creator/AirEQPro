import SwiftUI
import UniformTypeIdentifiers

/// Compact bottom studio audio player bar with file import (FLAC/WAV/MP3/M4A/AIFF),
/// live seek bar, track queue sheet, and steering-wheel / CarPlay synced transport.
public struct MiniAudioPlayerBar: View {
    let audioEngine: AirEQAudioEngine
    @State private var showFileImporter = false
    @State private var showLibrarySheet = false

    private let supportedAudioTypes: [UTType] = [
        .audio, .mp3, .wav, .aiff, .mpeg4Audio
    ]

    public init(audioEngine: AirEQAudioEngine) {
        self.audioEngine = audioEngine
    }

    public var body: some View {
        VStack(spacing: 8) {
            if audioEngine.duration > 0 {
                Slider(
                    value: Binding(
                        get: { audioEngine.currentTime },
                        set: { audioEngine.seek(to: $0) }
                    ),
                    in: 0...max(audioEngine.duration, 0.1)
                )
                .tint(AirEQTheme.accentCyan)
            }

            HStack(spacing: 10) {
                Button {
                    showLibrarySheet = true
                } label: {
                    HStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(AirEQTheme.surfaceElevated)
                                .frame(width: 38, height: 38)
                            Image(systemName: audioEngine.testSignalMode != .off ? "waveform.badge.magnifyingglass" : "music.note")
                                .foregroundStyle(audioEngine.testSignalMode != .off ? AirEQTheme.accentAmber : AirEQTheme.accentCyan)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(trackTitle)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(AirEQTheme.textPrimary)
                                .lineLimit(1)
                            Text(trackSubtitle)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(AirEQTheme.textSecondary)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer()

                Button {
                    showFileImporter = true
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AirEQTheme.textSecondary)
                        .frame(width: 34, height: 34)
                        .background(AirEQTheme.surfaceElevated, in: Circle())
                }

                Button {
                    audioEngine.playPreviousTrack()
                    HapticsManager.shared.toggleClick()
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(AirEQTheme.textPrimary)
                        .frame(width: 32, height: 32)
                }

                Button {
                    audioEngine.togglePlayPause()
                    HapticsManager.shared.toggleClick()
                } label: {
                    Image(systemName: audioEngine.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 38, height: 38)
                        .background(AirEQTheme.accentCyan, in: Circle())
                }

                Button {
                    audioEngine.playNextTrack()
                    HapticsManager.shared.toggleClick()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(AirEQTheme.textPrimary)
                        .frame(width: 32, height: 32)
                }
            }
        }
        .studioCard(cornerRadius: 16, padding: 10)
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: supportedAudioTypes,
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                Task { await audioEngine.importAudioFiles(urls: urls) }
            }
        }
        .sheet(isPresented: $showLibrarySheet) {
            AudioLibrarySheet(audioEngine: audioEngine, onRequestImport: {
                showLibrarySheet = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    showFileImporter = true
                }
            })
            .presentationDetents([.medium, .large])
            .preferredColorScheme(.dark)
        }
    }

    private var trackTitle: String {
        if audioEngine.testSignalMode != .off {
            return "Test Signal: \(audioEngine.testSignalMode.rawValue)"
        }
        return audioEngine.currentTrack?.title ?? "Import Audio or Use Test Signal"
    }

    private var trackSubtitle: String {
        if audioEngine.testSignalMode != .off {
            return "Live Calibration -> \(audioEngine.activeOutputRouteName)"
        }
        if let track = audioEngine.currentTrack {
            return "\(track.artist) • \(formatTime(audioEngine.currentTime)) / \(formatTime(audioEngine.duration))"
        }
        return "\(audioEngine.library.count) track(s) in CarPlay Library"
    }

    private func formatTime(_ sec: TimeInterval) -> String {
        let total = max(0, Int(sec.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

private struct AudioLibrarySheet: View {
    let audioEngine: AirEQAudioEngine
    let onRequestImport: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if audioEngine.library.isEmpty {
                    ContentUnavailableView {
                        Label("No Local Tracks Yet", systemImage: "music.note.list")
                    } description: {
                        Text("Import FLAC, WAV, MP3, or M4A tracks from Files or iCloud Drive to play through AirEQ Pro and CarPlay.")
                    } actions: {
                        Button("Import Audio Files") {
                            onRequestImport()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AirEQTheme.accentCyan)
                    }
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(audioEngine.library) { track in
                        Button {
                            audioEngine.playTrack(track)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.title)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(
                                            audioEngine.currentTrack?.id == track.id
                                                ? AirEQTheme.accentCyan
                                                : AirEQTheme.textPrimary
                                        )
                                    Text(track.artist)
                                        .font(.system(size: 12))
                                        .foregroundStyle(AirEQTheme.textSecondary)
                                }
                                Spacer()
                                Text(track.formattedDuration)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(AirEQTheme.textMuted)
                            }
                        }
                    }
                }
            }
            .navigationTitle("AirEQ Library")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Import") { onRequestImport() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
