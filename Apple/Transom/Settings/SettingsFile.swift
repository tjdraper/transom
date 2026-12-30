#if os(macOS)
import Foundation

/// One of the files in the folder of settings: JSON that a person can read and edit. What's in it that this
/// version of Transom doesn't know is left as it is, since other devices can share it.
struct SettingsFile {
    struct Unreadable: Error {}

    let url: URL

    /// Nothing when there's no file yet.
    func read() throws -> [String: Any] {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return [:]
        }
        guard let values = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Unreadable()
        }
        return values
    }

    /// Changes some of the values, and takes others out. A file that can't be read is never replaced, since its
    /// owner can still mend it.
    func change(_ changes: [String: Any], removing removed: Set<String> = []) throws {
        let values = try read().merging(changes) { $1 }.filter { !removed.contains($0.key) }
        let data = try JSONSerialization.data(
            withJSONObject: values, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try (data + Data("\n".utf8)).write(to: url, options: .atomic)
    }
}
#endif
