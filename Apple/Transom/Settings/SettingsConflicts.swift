#if os(macOS)
import Foundation

/// Other versions of a settings file, from two devices that changed it at the same time.
nonisolated struct SettingsConflicts {
    /// iCloud keeps the version that lost beside the file.
    private let versions: [NSFileVersion]
    /// Dropbox and Syncthing put it in a file of its own.
    private let copies: [URL]

    init(of file: URL) {
        versions = NSFileVersion.unresolvedConflictVersionsOfItem(at: file) ?? []
        let folder = file.deletingLastPathComponent()
        let stem = file.deletingPathExtension().lastPathComponent
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        copies = names.sorted()
            .filter { name in
                let rest = name.dropFirst(stem.count)
                return name.hasPrefix(stem) && name.hasSuffix(".json")
                    && (rest.hasPrefix(".sync-conflict-") || rest.hasPrefix(" (") && rest.contains("conflicted copy"))
            }
            .map { folder.appending(path: $0) }
            .filter { Self.values(in: $0) != nil }
    }

    var isEmpty: Bool {
        versions.isEmpty && copies.isEmpty
    }

    func merge(into values: inout SettingsValues) {
        for other in versions.map(\.url) + copies {
            Self.values(in: other).map { values.merge($0) }
        }
    }

    /// Only for once the file has what they had. One that couldn't be read is left for its owner.
    func settle() {
        for version in versions where Self.values(in: version.url) != nil {
            version.isResolved = true
            try? version.remove()
        }
        for copy in copies {
            try? FileManager.default.trashItem(at: copy, resultingItemURL: nil)
        }
    }

    private static func values(in file: URL) -> SettingsValues? {
        guard let data = try? file.readIfThere() else {
            return nil
        }
        return try? SettingsValues(data)
    }
}
#endif
