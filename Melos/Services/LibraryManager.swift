import Foundation
import AVFoundation

class LibraryManager: ObservableObject {
    @Published private(set) var tracks: [Track] = []
    @Published private(set) var folders: [Folder] = []

    /// Tracks the next color index to assign to imported tracks (cycles through 7 colors)
    private var nextColorIndex: Int = 0
    private var nextFolderColorIndex: Int = 0

    init() {
        loadLibrary()
        loadFolders()
        // Set next color index based on existing track count
        if !tracks.isEmpty {
            nextColorIndex = tracks.count % TrackColor.allCases.count
        }
        if !folders.isEmpty {
            nextFolderColorIndex = folders.count % TrackColor.allCases.count
        }
    }

    // MARK: - Computed

    /// Tracks sorted by import date, newest first
    var sortedTracks: [Track] {
        tracks.sorted { $0.importDate > $1.importDate }
    }

    /// Tracks not assigned to any folder, sorted newest first
    var libraryTracks: [Track] {
        sortedTracks.filter { $0.folderID == nil }
    }

    func track(for id: UUID) -> Track? {
        tracks.first { $0.id == id }
    }

    func folder(for id: UUID) -> Folder? {
        folders.first { $0.id == id }
    }

    /// Tracks inside a folder, sorted newest first
    func tracks(in folderID: UUID) -> [Track] {
        sortedTracks.filter { $0.folderID == folderID }
    }

    // MARK: - Import

    func importTracks(from urls: [URL]) {
        for url in urls {
            importSingleTrack(from: url)
        }
    }

    private func importSingleTrack(from sourceURL: URL) {
        let accessing = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessing { sourceURL.stopAccessingSecurityScopedResource() }
        }

        // Create a security-scoped bookmark so we can access this file across launches
        let bookmarkData = try? sourceURL.bookmarkData(
            options: .minimalBookmark,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )

        // Extract duration from the original file
        let asset = AVURLAsset(url: sourceURL)
        let duration = CMTimeGetSeconds(asset.duration)

        let fileName = sourceURL.lastPathComponent
        let title = sourceURL.deletingPathExtension().lastPathComponent

        let track = Track(
            fileName: fileName,
            title: title,
            duration: duration.isNaN ? 0 : duration,
            colorIndex: nextColorIndex,
            relativePath: "", // Not used for bookmark-based tracks
            bookmarkData: bookmarkData
        )

        nextColorIndex = (nextColorIndex + 1) % TrackColor.allCases.count
        tracks.append(track)
        saveLibrary()
    }

    // MARK: - Delete

    func deleteTrack(_ track: Track) {
        // Only delete the file if it's a legacy copied track (not a bookmark reference)
        if !track.usesBookmark {
            PersistenceService.deleteMusicFile(relativePath: track.relativePath)
        }
        tracks.removeAll { $0.id == track.id }
        saveLibrary()
    }

    func deleteTracks(ids: Set<UUID>) {
        for id in ids {
            if let track = track(for: id), !track.usesBookmark {
                PersistenceService.deleteMusicFile(relativePath: track.relativePath)
            }
        }
        tracks.removeAll { ids.contains($0.id) }
        saveLibrary()
    }

    // MARK: - Update

    func updateTrackColor(_ trackID: UUID, colorIndex: Int) {
        guard let index = tracks.firstIndex(where: { $0.id == trackID }) else { return }
        tracks[index].colorIndex = colorIndex
        saveLibrary()
    }

    // MARK: - Folders

    /// Creates a new folder at the top of the folders list.
    @discardableResult
    func createFolder(name: String) -> Folder {
        let folder = Folder(name: name, colorIndex: nextFolderColorIndex)
        nextFolderColorIndex = (nextFolderColorIndex + 1) % TrackColor.allCases.count
        folders.insert(folder, at: 0)
        saveFolders()
        return folder
    }

    func renameFolder(_ folderID: UUID, to newName: String) {
        guard let index = folders.firstIndex(where: { $0.id == folderID }) else { return }
        folders[index].name = newName
        saveFolders()
    }

    func updateFolderColor(_ folderID: UUID, colorIndex: Int) {
        guard let index = folders.firstIndex(where: { $0.id == folderID }) else { return }
        folders[index].colorIndex = colorIndex
        saveFolders()
    }

    func moveFolderUp(_ folderID: UUID) {
        guard let index = folders.firstIndex(where: { $0.id == folderID }), index > 0 else { return }
        folders.swapAt(index, index - 1)
        saveFolders()
    }

    func moveFolderDown(_ folderID: UUID) {
        guard let index = folders.firstIndex(where: { $0.id == folderID }), index < folders.count - 1 else { return }
        folders.swapAt(index, index + 1)
        saveFolders()
    }

    /// Deletes a folder and moves its tracks back to the main Library list.
    func deleteFolder(_ folderID: UUID) {
        for i in tracks.indices where tracks[i].folderID == folderID {
            tracks[i].folderID = nil
        }
        folders.removeAll { $0.id == folderID }
        saveFolders()
        saveLibrary()
    }

    func addTrack(_ trackID: UUID, toFolder folderID: UUID) {
        guard let index = tracks.firstIndex(where: { $0.id == trackID }) else { return }
        tracks[index].folderID = folderID
        saveLibrary()
    }

    func removeTrackFromFolder(_ trackID: UUID) {
        guard let index = tracks.firstIndex(where: { $0.id == trackID }) else { return }
        tracks[index].folderID = nil
        saveLibrary()
    }

    // MARK: - Persistence

    private func loadLibrary() {
        tracks = PersistenceService.load([Track].self, from: PersistenceService.libraryManifestURL) ?? []
    }

    private func saveLibrary() {
        PersistenceService.save(tracks, to: PersistenceService.libraryManifestURL)
    }

    private func loadFolders() {
        folders = PersistenceService.load([Folder].self, from: PersistenceService.foldersManifestURL) ?? []
    }

    private func saveFolders() {
        PersistenceService.save(folders, to: PersistenceService.foldersManifestURL)
    }
}
