#if os(macOS)
import Foundation

/// A file or folder that something outside Transom named.
nonisolated struct OutsideItem: Equatable, Sendable {
    /// Every path it can be known by, the one it was named with first. A project's own is without symlinks.
    let paths: [String]
    let isFolder: Bool

    /// Looks at this Mac's disk, which can be slow, so never on the main thread.
    @concurrent
    static func find(_ path: String) async -> OutsideItem {
        var isFolder: ObjCBool = false
        FileManager.default.fileExists(atPath: path, isDirectory: &isFolder)
        var paths = [path]
        // A link in a project is the project's file, wherever it leads.
        let inRealFolder = realPath(path.parentPath).map { $0.appendingPathComponent(path.lastPathComponent) }
        for other in [inRealFolder, realPath(path)].compactMap(\.self) where !paths.contains(other) {
            paths.append(other)
        }
        return OutsideItem(paths: paths, isFolder: isFolder.boolValue)
    }

    /// Foundation's own leaves out `/private`, which a project's path has.
    private static func realPath(_ path: String) -> String? {
        guard let found = realpath(path, nil) else {
            return nil
        }
        defer { free(found) }
        return String(cString: found)
    }

    /// Where it belongs among the folders of projects: in the innermost one it's in, and the path it has there.
    func place(among folders: [String]) -> (folder: String, path: String)? {
        for path in paths {
            let around = folders.filter(path.isInside).max { $0.utf8.count < $1.utf8.count }
            if let around {
                return (around, path)
            }
        }
        return nil
    }
}
#endif
