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

    /// Optional folder membership. When set, the track is hidden from the main Library list.
    var folderID: UUID?

    init(
        id: UUID = UUID(),
        fileName: String,
        title: String,
        duration: TimeInterval = 0,
        importDate: Date = Date(),
        colorIndex: Int = 0,
        relativePath: String,
        bookmarkData: Data? = nil,
        folderID: UUID? = nil
    ) {
        self.id = id
        self.fileName = fileName
        self.title = title
        self.duration = duration
        self.importDate = importDate
        self.colorIndex = colorIndex
        self.relativePath = relativePath
        self.bookmarkData = bookmarkData
        self.folderID = folderID
    }

    /// Resolves the file URL — tries bookmark first, falls back to relative path for legacy tracks
    var fileURL: URL {
        if let data = bookmarkData {
            if let url = resolveBookmark(data) {
                return url
            }
        }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent(relativePath)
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
            return url
        } catch {
            return nil
        }
    }
}
