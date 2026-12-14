import Foundation

/// Append-only log of counted plays, stored as Documents/playHistory.json.
///
/// Nothing in the app reads or displays this yet; it exists so the data is there
/// for a year-end recap. The file lives in Documents, so it is included in iPhone
/// backups and can be pulled out through the Files app (On My iPhone → Melos).
final class PlayHistoryService {
    private(set) var records: [PlayRecord]

    /// Saves happen off the main thread so a growing log never stalls the UI.
    private let saveQueue = DispatchQueue(label: "com.fledglinggames.melos.playHistory", qos: .utility)

    init() {
        let url = PersistenceService.playHistoryURL
        if let loaded = PersistenceService.load([PlayRecord].self, from: url) {
            records = loaded
        } else {
            records = []
            // A file that exists but can't be decoded must not be overwritten by the next
            // save — that would silently erase the whole history. Set it aside instead.
            if FileManager.default.fileExists(atPath: url.path) {
                let stamp = Int(Date().timeIntervalSince1970)
                let backup = url.deletingPathExtension().appendingPathExtension("unreadable-\(stamp).json")
                try? FileManager.default.moveItem(at: url, to: backup)
            }
        }
    }

    /// Logs one play of `track`, stamped with the current time.
    func record(_ track: Track) {
        records.append(PlayRecord(trackID: track.id, title: track.title))
        let snapshot = records
        saveQueue.async {
            PersistenceService.save(snapshot, to: PersistenceService.playHistoryURL)
        }
    }
}
