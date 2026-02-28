import Foundation

struct Track: Codable, Identifiable {
    let id: UUID
    let fileName: String
    let title: String
    let duration: TimeInterval
    let importDate: Date
    var colorIndex: Int

    /// Relative path within the app's Documents directory (legacy imports that used copy)
    let relativePath: String

    /// Security-scoped bookmark data for referencing the original file without copying
    var bookmarkData: Data?

    init(
        id: UUID = UUID(),
        fileName: String,
        title: String,
        duration: TimeInterval = 0,
        importDate: Date = Date(),
        colorIndex: Int = 0,
        relativePath: String,
        bookmarkData: Data? = nil
    ) {
        self.id = id
        self.fileName = fileName
        self.title = title
        self.duration = duration
        self.importDate = importDate
        self.colorIndex = colorIndex
        self.relativePath = relativePath
        self.bookmarkData = bookmarkData
    }

    /// Resolves the file URL — tries bookmark first, falls back to relative path for legacy tracks
    var fileURL: URL {
        if let data = bookmarkData {
            print("[Track.fileURL] '\(title)' has bookmarkData (\(data.count) bytes), attempting resolve...")
            if let url = resolveBookmark(data) {
                print("[Track.fileURL] '\(title)' bookmark resolved to: \(url.path)")
                let exists = FileManager.default.fileExists(atPath: url.path)
                print("[Track.fileURL] '\(title)' file exists at resolved path: \(exists)")
                if !exists {
                    print("[Track.fileURL] ⚠️ '\(title)' RESOLVED BOOKMARK BUT FILE DOES NOT EXIST at \(url.path)")
                }
                let readable = FileManager.default.isReadableFile(atPath: url.path)
                print("[Track.fileURL] '\(title)' file readable: \(readable)")
                return url
            } else {
                print("[Track.fileURL] ⚠️ '\(title)' BOOKMARK RESOLUTION FAILED — falling back to relativePath")
            }
        } else {
            print("[Track.fileURL] '\(title)' no bookmarkData, using relativePath: '\(relativePath)'")
        }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let fallbackURL = docs.appendingPathComponent(relativePath)
        print("[Track.fileURL] '\(title)' fallback URL: \(fallbackURL.path), exists: \(FileManager.default.fileExists(atPath: fallbackURL.path))")
        return fallbackURL
    }

    /// Whether this track uses a bookmark (reference) vs a copied file
    var usesBookmark: Bool {
        bookmarkData != nil
    }

    private func resolveBookmark(_ data: Data) -> URL? {
        var isStale = false
        do {
            let url = try URL(
                resolvingBookmarkData: data,
                bookmarkDataIsStale: &isStale
            )
            if isStale {
                print("[Track.resolveBookmark] ⚠️ '\(title)' BOOKMARK IS STALE — URL: \(url.path)")
            }
            return url
        } catch {
            print("[Track.resolveBookmark] ❌ '\(title)' BOOKMARK RESOLUTION THREW ERROR: \(error)")
            return nil
        }
    }
}
