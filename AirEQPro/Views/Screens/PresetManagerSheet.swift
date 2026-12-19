import SwiftUI
import UniformTypeIdentifiers

public struct PresetJSONDocument: FileDocument {
    public static var readableContentTypes: [UTType] { [.json] }
    public var data: Data

    public init(data: Data = Data()) {
        self.data = data
    }

    public init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Categorized Preset Manager supporting CarPlay Cabin Presets, Studio/Genre curves,
/// saving custom presets, and JSON import/export via iOS Files.
public struct PresetManagerSheet: View {
    @Bindable var store: EQStateStore
    @Environment(\.dismiss) private var dismiss

    @State private var selectedCategory: PresetCategory = .carPlay
    @State private var newPresetName: String = ""
    @State private var newPresetNotes: String = ""
    @State private var showSavePrompt = false
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var exportDocument = PresetJSONDocument()
    @State private var statusMessage: String?

    public init(store: EQStateStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                // Category Filter Bar
                Picker("Category", selection: $selectedCategory) {
                    ForEach(PresetCategory.allCases) { category in
                        Text(category.rawValue).tag(category)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                if let statusMessage {
                    Text(statusMessage)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AirEQTheme.accentGreen)
                        .padding(.horizontal)
                }

                List {
                    let filtered = store.allPresets.filter { $0.category == selectedCategory }
                    if filtered.isEmpty {
                        Text("No \(selectedCategory.rawValue.lowercased()) presets yet. Tap 'Save Current' to store your custom curve.")
                            .font(.system(size: 13))
                            .foregroundStyle(AirEQTheme.textSecondary)
                            .listRowBackground(AirEQTheme.surface)
                    } else {
                        ForEach(filtered) { preset in
                            Button {
                                store.applyPreset(preset)
                                dismiss()
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(spacing: 6) {
                                            Text(preset.name)
                                                .font(.system(size: 15, weight: .bold))
                                                .foregroundStyle(
                                                    store.activePresetName == preset.name
                                                        ? AirEQTheme.accentCyan
                                                        : AirEQTheme.textPrimary
                                                )
                                            if !preset.isFactory {
                                                Text("CUSTOM")
                                                    .font(.system(size: 8, weight: .heavy, design: .monospaced))
                                                    .padding(.horizontal, 5)
                                                    .padding(.vertical, 2)
                                                    .background(AirEQTheme.accentIndigo.opacity(0.25), in: Capsule())
                                                    .foregroundStyle(AirEQTheme.accentIndigo)
                                            }
                                        }
                                        if !preset.notes.isEmpty {
                                            Text(preset.notes)
                                                .font(.system(size: 12))
                                                .foregroundStyle(AirEQTheme.textSecondary)
                                        }
                                    }
                                    Spacer()
                                    if store.activePresetName == preset.name {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(AirEQTheme.accentCyan)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                            .listRowBackground(AirEQTheme.surface)
                            .swipeActions(edge: .trailing) {
                                if !preset.isFactory {
                                    Button(role: .destructive) {
                                        store.deleteCustomPreset(preset)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .background(AirEQTheme.background.ignoresSafeArea())
            .navigationTitle("EQ Presets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button {
                        showSavePrompt = true
                    } label: {
                        Label("Save", systemImage: "plus.circle.fill")
                    }
                    Menu {
                        Button {
                            if let data = try? store.exportPresetsJSON() {
                                exportDocument = PresetJSONDocument(data: data)
                                showExporter = true
                            }
                        } label: {
                            Label("Export Presets (JSON)", systemImage: "square.and.arrow.up")
                        }

                        Button {
                            showImporter = true
                        } label: {
                            Label("Import Presets (JSON)", systemImage: "square.and.arrow.down")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Save Custom Preset", isPresented: $showSavePrompt) {
                TextField("Preset Name (e.g. My Civic CarPlay)", text: $newPresetName)
                TextField("Notes (Optional)", text: $newPresetNotes)
                Button("Save") {
                    store.saveCustomPreset(name: newPresetName, notes: newPresetNotes)
                    selectedCategory = .custom
                    newPresetName = ""
                    newPresetNotes = ""
                    statusMessage = "Saved to Custom Presets (synced with CarPlay & AUv3)"
                }
                Button("Cancel", role: .cancel) {}
            }
            .fileExporter(
                isPresented: $showExporter,
                document: exportDocument,
                contentType: .json,
                defaultFilename: "AirEQPro-Presets"
            ) { result in
                if case .success = result {
                    statusMessage = "Exported presets JSON successfully."
                }
            }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url),
                       let count = try? store.importPresetsJSON(data) {
                        selectedCategory = .custom
                        statusMessage = "Imported \(count) preset(s)."
                    }
                }
            }
        }
    }
}
