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

    /// Result of resolving a track's file location.
    struct ResolvedFile {
        let url: URL
        /// The bookmark resolved but should be re-created from the resolved URL.
        let isStale: Bool
        /// The URL is outside our sandbox and requires startAccessingSecurityScopedResource().
        let needsSecurityScope: Bool
    }

    /// Resolves the file URL — bookmark first, relative path for legacy copied tracks.
    /// Returns nil when the file can't be located (e.g. bookmarks invalidated by a
    /// device restore, or the file was moved/deleted in Files).
    func resolveFile() -> ResolvedFile? {
        if let data = bookmarkData {
            var isStale = false
            guard let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &isStale) else {
                return nil
            }
            return ResolvedFile(url: url, isStale: isStale, needsSecurityScope: true)
        }
        guard !relativePath.isEmpty else { return nil }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = docs.appendingPathComponent(relativePath)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return ResolvedFile(url: url, isStale: false, needsSecurityScope: false)
    }

    /// Whether this track uses a bookmark (reference) vs a copied file
    var usesBookmark: Bool {
        bookmarkData != nil
    }
}
