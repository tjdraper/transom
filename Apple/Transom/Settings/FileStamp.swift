#if os(macOS)
import Foundation

/// A file in the settings folder, as it was when it was last read.
nonisolated struct FileStamp: Equatable {
    let url: URL
    /// Its path in the folder that was listed.
    let name: String
    private let modified: Date?
    private let size: Int?

    /// Every file in a folder and the folders in it, in the order of their paths. Nothing when there's no such
    /// folder, and nil when it's there and can't be read.
    static func files(in folder: URL) -> [FileStamp]? {
        guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else {
            return []
        }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey]
        var isWhole = true
        let found = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: Array(keys),
            options: [.skipsPackageDescendants, .producesRelativePathURLs]
        ) { _, _ in
            isWhole = false
            return false
        }
        let files = (found?.allObjects as? [URL] ?? []).compactMap { url -> FileStamp? in
            // Everything in iCloud Drive inside a folder like `.setup` is marked hidden, so only names tell.
            guard !url.relativePath.split(separator: "/").contains(where: { $0.hasPrefix(".") }),
                  let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else {
                return nil
            }
            return FileStamp(
                url: url.absoluteURL, name: url.relativePath, modified: values.contentModificationDate,
                size: values.fileSize
            )
        }
        return isWhole ? files.sorted { $0.name < $1.name } : nil
    }

    /// The same file, named from the folder outside of the one that was listed.
    func inside(_ folder: String) -> FileStamp {
        FileStamp(url: url, name: "\(folder)/\(name)", modified: modified, size: size)
    }

    /// Whether a copy of a file, which keeps the time it was changed, is of the file as it is now.
    func isCopy(of other: FileStamp) -> Bool {
        name == other.name && size == other.size && modified == other.modified
    }
}
#endif
