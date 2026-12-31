#if os(macOS)
import Foundation

/// A file in the settings folder, as it was when it was last read.
struct FileStamp: Equatable {
    let url: URL
    private let modified: Date?
    private let size: Int?

    /// Every file in a folder and the folders in it, in the order of their paths.
    static func files(in folder: URL) -> [FileStamp] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey]
        let found = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles, .skipsPackageDescendants]
        )
        return (found?.allObjects as? [URL] ?? []).compactMap { url in
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else {
                return nil
            }
            return FileStamp(url: url, modified: values.contentModificationDate, size: values.fileSize)
        }
        .sorted { $0.url.path < $1.url.path }
    }
}
#endif
