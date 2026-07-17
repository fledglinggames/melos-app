import SwiftUI

private enum ActiveSheet: Identifiable {
    case documentPicker
    case colorPicker(UUID)
    case newFolder
    case renameFolder(UUID)
    case folderColorPicker(UUID)
    case addToFolder(UUID)

    var id: String {
        switch self {
        case .documentPicker: return "documentPicker"
        case .colorPicker(let trackID): return "colorPicker-\(trackID)"
        case .newFolder: return "newFolder"
        case .renameFolder(let folderID): return "renameFolder-\(folderID)"
        case .folderColorPicker(let folderID): return "folderColorPicker-\(folderID)"
        case .addToFolder(let trackID): return "addToFolder-\(trackID)"
        }
    }
}

struct LibraryView: View {
    @Binding var selectedTab: Int
    @EnvironmentObject var libraryManager: LibraryManager
    @EnvironmentObject var queueManager: QueueManager
    @EnvironmentObject var audioEngine: AudioEngine
    @State private var activeSheet: ActiveSheet?
    @State private var folderPendingDeletion: UUID?
    @State private var isSelecting = false
    @State private var selectedIDs: Set<UUID> = []
    @State private var showDeleteConfirmation = false
    @State private var importSummary: LibraryManager.ImportResult?

    private var tracks: [Track] {
        libraryManager.libraryTracks
    }

    private var folders: [Folder] {
        libraryManager.folders
    }

    var body: some View {
        NavigationView {
            List {
                if tracks.isEmpty && folders.isEmpty {
                    Section {
                        VStack(spacing: 16) {
                            Image(systemName: "music.note")
                                .font(.system(size: 48))
                                .foregroundColor(.secondary)
                            Text("No Music Yet")
                                .font(.title3.weight(.medium))
                            Text("Tap + to import MP3 files")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                        .listRowSeparator(.hidden)
                    }
                } else {
                    if !tracks.isEmpty {
                        Section {
                            ForEach(tracks) { track in
                                TrackRowView(
                                    track: track,
                                    isSelected: selectedIDs.contains(track.id),
                                    isSelecting: isSelecting,
                                    isUnavailable: libraryManager.unavailableTrackIDs.contains(track.id),
                                    onTap: {
                                        if isSelecting {
                                            toggleSelection(track.id)
                                        } else {
                                            playTrack(track)
                                        }
                                    },
                                    onAddToQueue: {
                                        queueManager.addToQueue(trackID: track.id)
                                    },
                                    onChangeColor: {
                                        activeSheet = .colorPicker(track.id)
                                    },
                                    onAddToFolder: {
                                        activeSheet = .addToFolder(track.id)
                                    }
                                )
                            }
                            .onDelete(perform: deleteTracks)
                        }
                    }

                    Section {
                        if folders.isEmpty {
                            Text("No folders yet.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        } else {
                            ForEach(Array(folders.enumerated()), id: \.element.id) { index, folder in
                                ZStack {
                                    NavigationLink {
                                        FolderView(folderID: folder.id, selectedTab: $selectedTab)
                                    } label: {
                                        EmptyView()
                                    }
                                    .opacity(0)

                                    FolderRowView(
                                        folder: folder,
                                        trackCount: libraryManager.tracks(in: folder.id).count,
                                        canMoveUp: index > 0,
                                        canMoveDown: index < folders.count - 1,
                                        onRename: { activeSheet = .renameFolder(folder.id) },
                                        onChangeColor: { activeSheet = .folderColorPicker(folder.id) },
                                        onMoveUp: { libraryManager.moveFolderUp(folder.id) },
                                        onMoveDown: { libraryManager.moveFolderDown(folder.id) },
                                        onDelete: { folderPendingDeletion = folder.id }
                                    )
                                }
                            }
                        }
                    } header: {
                        HStack {
                            Text("Folders")
                            Spacer()
                            Button {
                                activeSheet = .newFolder
                            } label: {
                                Image(systemName: "plus")
                                    .font(.body)
                            }
                        }
                        .textCase(nil)
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Library")
            .onChange(of: audioEngine.relinkRequested) { requested in
                guard requested else { return }
                audioEngine.relinkRequested = false
                // Let the alert finish dismissing before presenting the picker sheet
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    activeSheet = .documentPicker
                }
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if isSelecting {
                        Button("Cancel") {
                            isSelecting = false
                            selectedIDs.removeAll()
                        }
                    } else if !libraryManager.tracks.isEmpty {
                        Menu {
                            Button {
                                isSelecting = true
                                selectedIDs.removeAll()
                            } label: {
                                Label("Select Files to Delete", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    if isSelecting {
                        Button("Delete") {
                            if !selectedIDs.isEmpty {
                                showDeleteConfirmation = true
                            }
                        }
                        .foregroundColor(.red)
                        .disabled(selectedIDs.isEmpty)
                    } else {
                        Button {
                            activeSheet = .documentPicker
                        } label: {
                            Image(systemName: "plus")
                        }
                    }
                }
            }
            .sheet(item: $activeSheet) { sheet in
                switch sheet {
                case .documentPicker:
                    DocumentPickerView { urls in
                        let result = libraryManager.importTracks(from: urls)
                        // Plain imports stay silent; surface re-links and failures
                        if result.relinkedCount > 0 || result.failedCount > 0 {
                            importSummary = result
                        }
                    }
                case .colorPicker(let trackID):
                    if let track = libraryManager.track(for: trackID) {
                        ColorPickerSheet(
                            currentColorIndex: track.colorIndex,
                            onSelect: { newIndex in
                                libraryManager.updateTrackColor(trackID, colorIndex: newIndex)
                                activeSheet = nil
                            },
                            onCancel: { activeSheet = nil }
                        )
                    }
                case .newFolder:
                    FolderNameSheet(
                        title: "New Folder",
                        initialName: "",
                        confirmLabel: "Create",
                        onConfirm: { name in
                            libraryManager.createFolder(name: name)
                            activeSheet = nil
                        },
                        onCancel: { activeSheet = nil }
                    )
                case .renameFolder(let folderID):
                    if let folder = libraryManager.folder(for: folderID) {
                        FolderNameSheet(
                            title: "Rename Folder",
                            initialName: folder.name,
                            confirmLabel: "Rename",
                            onConfirm: { name in
                                libraryManager.renameFolder(folderID, to: name)
                                activeSheet = nil
                            },
                            onCancel: { activeSheet = nil }
                        )
                    }
                case .folderColorPicker(let folderID):
                    if let folder = libraryManager.folder(for: folderID) {
                        ColorPickerSheet(
                            currentColorIndex: folder.colorIndex,
                            onSelect: { newIndex in
                                libraryManager.updateFolderColor(folderID, colorIndex: newIndex)
                                activeSheet = nil
                            },
                            onCancel: { activeSheet = nil }
                        )
                    }
                case .addToFolder(let trackID):
                    FolderPickerSheet(
                        folders: libraryManager.folders,
                        onSelect: { folderID in
                            libraryManager.addTrack(trackID, toFolder: folderID)
                            activeSheet = nil
                        },
                        onCancel: { activeSheet = nil }
                    )
                }
            }
            .alert("Delete Selected?", isPresented: $showDeleteConfirmation) {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    for id in selectedIDs {
                        queueManager.removeItems(forTrackID: id)
                    }
                    libraryManager.deleteTracks(ids: selectedIDs)
                    selectedIDs.removeAll()
                    isSelecting = false
                }
            } message: {
                Text("This will permanently delete \(selectedIDs.count) track\(selectedIDs.count == 1 ? "" : "s").")
            }
            .alert(
                "Delete folder?",
                isPresented: Binding(
                    get: { folderPendingDeletion != nil },
                    set: { if !$0 { folderPendingDeletion = nil } }
                ),
                presenting: folderPendingDeletion
            ) { folderID in
                Button("Cancel", role: .cancel) { folderPendingDeletion = nil }
                Button("Delete", role: .destructive) {
                    libraryManager.deleteFolder(folderID)
                    folderPendingDeletion = nil
                }
            } message: { _ in
                Text("This will put all the songs back in the Library list.")
            }
            .alert(
                "Import Finished",
                isPresented: Binding(
                    get: { importSummary != nil },
                    set: { if !$0 { importSummary = nil } }
                ),
                presenting: importSummary
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { summary in
                Text(importSummaryMessage(summary))
            }
        }
        .navigationViewStyle(.stack)
    }

    private func importSummaryMessage(_ summary: LibraryManager.ImportResult) -> String {
        var lines: [String] = []
        if summary.importedCount > 0 {
            lines.append("Added \(summary.importedCount) new song\(summary.importedCount == 1 ? "" : "s").")
        }
        if summary.relinkedCount > 0 {
            lines.append("Re-linked \(summary.relinkedCount) existing song\(summary.relinkedCount == 1 ? "" : "s") — colors, folders, and order were kept.")
        }
        if summary.failedCount > 0 {
            lines.append("\(summary.failedCount) file\(summary.failedCount == 1 ? "" : "s") couldn't be imported.")
        }
        return lines.joined(separator: "\n")
    }

    private func playTrack(_ track: Track) {
        if let existingIndex = queueManager.items.firstIndex(where: { $0.trackID == track.id }) {
            queueManager.jumpTo(index: existingIndex)
        } else {
            queueManager.addToQueue(trackID: track.id)
            queueManager.jumpTo(index: queueManager.count - 1)
        }
        audioEngine.playCurrentQueueItem()
        selectedTab = 1
    }

    private func toggleSelection(_ id: UUID) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    private func deleteTracks(at offsets: IndexSet) {
        let list = tracks
        for index in offsets {
            let track = list[index]
            queueManager.removeItems(forTrackID: track.id)
            libraryManager.deleteTrack(track)
        }
    }
}
