#if os(macOS)
import Foundation

/// Reading and changing files that iCloud, or another program that shares a folder, may be changing too.
nonisolated extension URL {
    /// Whether only its name is on this device, so reading it would wait for the network.
    var isOnlyInCloud: Bool {
        var status = stat()
        return lstat(path(percentEncoded: false), &status) == 0 && status.st_flags & UInt32(SF_DATALESS) != 0
    }

    func readIfThere() throws -> Data? {
        do {
            return try Data(contentsOf: self)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    /// Nil when there's no such file.
    func readCoordinated() throws -> Data? {
        var failure: NSError?
        var result: Result<Data?, any Error>?
        NSFileCoordinator().coordinate(readingItemAt: self, options: .withoutChanges, error: &failure) { place in
            result = Result { try place.readIfThere() }
        }
        return try Self.outcome(result, failure)
    }

    /// Nothing that takes turns with other programs changes the file while `change` runs.
    func changeCoordinated<Value>(_ change: (URL) throws -> Value) throws -> Value {
        var failure: NSError?
        var result: Result<Value, any Error>?
        NSFileCoordinator().coordinate(writingItemAt: self, options: .forMerging, error: &failure) { place in
            result = Result { try change(place) }
        }
        return try Self.outcome(result, failure)
    }

    private static func outcome<Value>(_ result: Result<Value, any Error>?, _ failure: NSError?) throws -> Value {
        guard let result else {
            throw failure ?? CocoaError(.fileReadUnknown)
        }
        return try result.get()
    }

    /// Copies a file so that there's never part of one at `place`, and with the time it was changed.
    func copyWhole(to place: URL) throws {
        let files = FileManager.default
        let folder = place.deletingLastPathComponent()
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let arriving = folder.appending(path: ".\(UUID().uuidString)")
        do {
            try files.copyItem(at: self, to: arriving)
            // Not every disk that it can come from keeps it.
            let modified = try files.attributesOfItem(atPath: path(percentEncoded: false))[.modificationDate]
            try modified.map { modified in
                try files.setAttributes(
                    [.modificationDate: modified], ofItemAtPath: arriving.path(percentEncoded: false)
                )
            }
            guard rename(arriving.path(percentEncoded: false), place.path(percentEncoded: false)) == 0 else {
                throw CocoaError(.fileWriteUnknown)
            }
        } catch {
            try? files.removeItem(at: arriving)
            throw error
        }
    }
}
#endif
