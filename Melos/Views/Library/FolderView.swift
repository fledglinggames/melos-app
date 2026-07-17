import SwiftUI

private enum FolderSheet: Identifiable {
    case colorPicker(UUID)

    var id: String {
        switch self {
        case .colorPicker(let trackID): return "colorPicker-\(trackID)"
        }
    }
}

struct FolderView: View {
    let folderID: UUID
    @Binding var selectedTab: Int
    @EnvironmentObject var libraryManager: LibraryManager
    @EnvironmentObject var queueManager: QueueManager
    @EnvironmentObject var audioEngine: AudioEngine
    @State private var activeSheet: FolderSheet?

    private var folder: Folder? {
        libraryManager.folder(for: folderID)
    }

    private var tracks: [Track] {
        libraryManager.tracks(in: folderID)
    }

    var body: some View {
        Group {
            if tracks.isEmpty {
                VStack(spacing: 16) {
                    Image(systemName: "folder")
                        .font(.system(size: 48))
                        .foregroundColor(.secondary)
                    Text("Empty Folder")
                        .font(.title3.weight(.medium))
                    Text("Add tracks from the Library using the track menu.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
            } else {
                List {
                    ForEach(tracks) { track in
                        TrackRowView(
                            track: track,
                            isSelected: false,
                            isSelecting: false,
                            isUnavailable: libraryManager.unavailableTrackIDs.contains(track.id),
                            onTap: {
                                playTrack(track)
                            },
                            onAddToQueue: {
                                queueManager.addToQueue(trackID: track.id)
                            },
                            onChangeColor: {
                                activeSheet = .colorPicker(track.id)
                            },
                            onRemoveFromFolder: {
                                libraryManager.removeTrackFromFolder(track.id)
                            }
                        )
                    }
                    .onDelete(perform: deleteTracks)
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle(folder?.name ?? "Folder")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .colorPicker(let trackID):
                if let track = libraryManager.track(for: trackID) {
                    ColorPickerSheet(
                        currentColorIndex: track.colorIndex,
                        onSelect: { newIndex in
                            libraryManager.updateTrackColor(trackID, colorIndex: newIndex)
                            activeSheet = nil
                        },
                        onCancel: {
                            activeSheet = nil
                        }
                    )
                }
            }
        }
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

    private func deleteTracks(at offsets: IndexSet) {
        let list = tracks
        for index in offsets {
            let track = list[index]
            queueManager.removeItems(forTrackID: track.id)
            libraryManager.deleteTrack(track)
        }
    }
}
