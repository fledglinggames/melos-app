import Foundation
import AVFoundation

class LibraryManager: ObservableObject {
    @Published private(set) var tracks: [Track] = []
    @Published private(set) var folders: [Folder] = []

    /// Tracks whose file can no longer be reached (bookmark invalidated by a device
    /// restore, or the file was moved/deleted in Files). Re-importing the same file
    /// re-links these entries instead of creating duplicates.
    @Published private(set) var unavailableTrackIDs: Set<UUID> = []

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
        refreshAvailability()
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

    // MARK: - File Availability

    /// Re-checks every track's file, marking unreachable ones and refreshing any
    /// bookmarks iOS reports as stale.
    func refreshAvailability() {
        var unavailable = Set<UUID>()
        var refreshedStaleBookmark = false

        for index in tracks.indices {
            guard let resolved = tracks[index].resolveFile() else {
                unavailable.insert(tracks[index].id)
                continue
            }
            guard resolved.needsSecurityScope else { continue }

            let accessing = resolved.url.startAccessingSecurityScopedResource()
            defer {
                if accessing { resolved.url.stopAccessingSecurityScopedResource() }
            }

            if (try? resolved.url.checkResourceIsReachable()) != true {
                unavailable.insert(tracks[index].id)
            } else if resolved.isStale, let fresh = try? resolved.url.bookmarkData() {
                tracks[index].bookmarkData = fresh
                refreshedStaleBookmark = true
            }
        }

        unavailableTrackIDs = unavailable
        if refreshedStaleBookmark {
            saveLibrary()
        }
    }

    /// Called when playback discovers a track's file can't be read.
    func markUnavailable(_ trackID: UUID) {
        unavailableTrackIDs.insert(trackID)
    }

    /// Re-creates a track's bookmark from a freshly resolved URL (stale bookmark refresh).
    func refreshBookmark(for trackID: UUID, from url: URL) {
        guard let index = tracks.firstIndex(where: { $0.id == trackID }) else { return }
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing { url.stopAccessingSecurityScopedResource() }
        }
        guard let fresh = try? url.bookmarkData() else { return }
        tracks[index].bookmarkData = fresh
        saveLibrary()
    }

    // MARK: - Import

    struct ImportResult: Identifiable {
        let id = UUID()
        var importedCount = 0
        var relinkedCount = 0
        var failedCount = 0
    }

    @discardableResult
    func importTracks(from urls: [URL]) -> ImportResult {
        var result = ImportResult()
        for url in urls {
            switch importSingleTrack(from: url) {
            case .imported: result.importedCount += 1
            case .relinked: result.relinkedCount += 1
            case .failed: result.failedCount += 1
            }
        }
        return result
    }

    private enum ImportOutcome {
        case imported
        case relinked
        case failed
    }

    private func importSingleTrack(from sourceURL: URL) -> ImportOutcome {
        let accessing = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessing { sourceURL.stopAccessingSecurityScopedResource() }
        }

        // Create a security-scoped bookmark so we can access this file across launches.
        // Full (non-minimal) bookmarks survive file moves/renames within Files.
        guard let bookmarkData = try? sourceURL.bookmarkData(
            options: [],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) else {
            return .failed
        }

        let fileName = sourceURL.lastPathComponent

        // Repair path: if this file matches a track whose file went missing (e.g. a
        // device restore invalidated its bookmark), re-link that track in place —
        // keeping its color, folder, and position — instead of creating a duplicate.
        if let index = tracks.firstIndex(where: { unavailableTrackIDs.contains($0.id) && $0.fileName == fileName }) {
            tracks[index].bookmarkData = bookmarkData
            unavailableTrackIDs.remove(tracks[index].id)
            saveLibrary()
            return .relinked
        }

        // Extract duration from the original file
        let asset = AVURLAsset(url: sourceURL)
        let duration = CMTimeGetSeconds(asset.duration)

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
        return .imported
    }

    // MARK: - Delete

    func deleteTrack(_ track: Track) {
        // Only delete the file if it's a legacy copied track (not a bookmark reference)
        if !track.usesBookmark {
            PersistenceService.deleteMusicFile(relativePath: track.relativePath)
        }
        tracks.removeAll { $0.id == track.id }
        unavailableTrackIDs.remove(track.id)
        saveLibrary()
    }

    func deleteTracks(ids: Set<UUID>) {
        for id in ids {
            if let track = track(for: id), !track.usesBookmark {
                PersistenceService.deleteMusicFile(relativePath: track.relativePath)
            }
        }
        tracks.removeAll { ids.contains($0.id) }
        unavailableTrackIDs.subtract(ids)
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
