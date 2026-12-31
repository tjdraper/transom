#if os(macOS)
import Foundation
import os
import Synchronization

/// The folder that settings are kept in. It can be in iCloud, or on a server that's gone, so everything here happens
/// away from the main thread, and the app itself only reads the copy on this device.
nonisolated final class SettingsFolder: Sendable {
    /// What this device has changed since the folder last had it.
    struct Waiting: Sendable {
        let names: Set<String>
        let values: Data
    }

    enum FileState: Sendable, Equatable {
        case read(Data)
        case missing
        /// It isn't valid JSON.
        case unreadable
        /// It's in the cloud, and on its way here.
        case downloading
        case failed
    }

    enum Problem: Equatable {
        case notFound
        /// macOS, or the folder's own permissions, keep Transom out.
        case refused
        case notWritten
    }

    struct Found: Sendable {
        var files: [SettingsFile: FileState] = [:]
        var problem: Problem?
        /// Whether the copy has other themes or fonts than before.
        var hasOtherFiles = false
        var isDownloading = false
    }

    static let foldersOfFiles = ["Themes", "Fonts"]
    private static let logger = Logger(subsystem: "transom.app", category: "settings")

    let url: URL
    /// Whether other devices may use it too.
    let isShared: Bool
    private let copy: URL
    private let queue = DispatchQueue(label: "transom.settings", qos: .userInitiated)
    private let downloads = Mutex<Set<URL>>([])
    private let onDownload: @Sendable () -> Void

    /// `copy` is where its themes and fonts are copied to. `onDownload` is called when a file has come from the cloud.
    init(url: URL, isShared: Bool, copy: URL, onDownload: @escaping @Sendable () -> Void) {
        self.url = url
        self.isShared = isShared
        self.copy = copy
        self.onDownload = onDownload
    }

    /// Gives the folder what's waiting for it, and reads what it has.
    func synchronize(_ waiting: [SettingsFile: Waiting]) async -> Found {
        await withCheckedContinuation { done in
            queue.async { done.resume(returning: self.found(waiting)) }
        }
    }

    /// For the folder that's always on this device, before there's anything on screen.
    func synchronizeNow(_ waiting: [SettingsFile: Waiting]) -> Found {
        queue.sync { found(waiting) }
    }

    func onQueue<Result: Sendable>(_ work: @escaping @Sendable () throws -> Result) async throws -> Result {
        try await withCheckedThrowingContinuation { done in
            queue.async { done.resume(with: Swift.Result { try work() }) }
        }
    }

    // MARK: Reading it

    private func found(_ waiting: [SettingsFile: Waiting]) -> Found {
        var found = Found()
        if let problem = problemWithFolder() {
            found.problem = problem
            return found
        }
        for file in SettingsFile.allCases {
            do {
                found.files[file] = try state(of: file, waiting[file])
            } catch {
                Self.logger.error("a settings file couldn't be used: \((error as NSError).code, privacy: .public)")
                found.files[file] = .failed
                found.problem = waiting[file] == nil ? .refused : .notWritten
            }
        }
        for name in Self.foldersOfFiles {
            copyFiles(in: name, &found)
        }
        found.isDownloading = found.isDownloading || found.files.values.contains(.downloading)
        return found
    }

    private func problemWithFolder() -> Problem? {
        do {
            _ = try FileManager.default.contentsOfDirectory(atPath: url.path(percentEncoded: false))
            return nil
        } catch CocoaError.fileReadNoPermission {
            return .refused
        } catch CocoaError.fileReadNoSuchFile {
            return isShared ? .notFound : nil
        } catch {
            return .notFound
        }
    }

    private func state(of file: SettingsFile, _ waiting: Waiting?) throws -> FileState {
        // The file itself is changed, and never a link to it replaced.
        let place = url.appending(path: file.rawValue).resolvingSymlinksInPath()
        guard !place.isOnlyInCloud else {
            download(place)
            return .downloading
        }
        let conflicts = SettingsConflicts(of: place)
        guard waiting != nil || !conflicts.isEmpty else {
            return Self.state(of: try place.readCoordinated())
        }
        return try place.changeCoordinated { place in
            let data = try place.readIfThere()
            var state = Self.state(of: data)
            guard state != .unreadable else {
                return state
            }
            let before = try data.map(SettingsValues.init)
            var after = before ?? SettingsValues()
            conflicts.merge(into: &after)
            if let waiting {
                let values = try SettingsValues(waiting.values)
                if before == nil {
                    after.merge(values)
                }
                after.takeNewer(waiting.names, from: values)
            }
            if before.map(after.isSame) != true {
                try createFolderIfHere()
                let data = try after.written()
                try data.write(to: place, options: .atomic)
                state = .read(data)
            }
            conflicts.settle()
            return state
        }
    }

    private static func state(of data: Data?) -> FileState {
        guard let data else {
            return .missing
        }
        return (try? SettingsValues(data)) == nil ? .unreadable : .read(data)
    }

    /// A shared folder that's gone may only be on a disk that isn't connected, so it's never made again.
    private func createFolderIfHere() throws {
        if !isShared {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    // MARK: Themes and fonts

    private func copyFiles(in name: String, _ found: inout Found) {
        let copy = copy.appending(path: name)
        // One that can't be listed may still have them, so the copies stay.
        guard let files = FileStamp.files(in: url.appending(path: name)), let copies = FileStamp.files(in: copy) else {
            return
        }
        let known = Dictionary(uniqueKeysWithValues: copies.map { ($0.name, $0) })
        for file in files where known[file.name]?.isCopy(of: file) != true {
            if file.url.isOnlyInCloud {
                download(file.url)
                found.isDownloading = true
                continue
            }
            do {
                try file.url.copyWhole(to: copy.appending(path: file.name))
                found.hasOtherFiles = true
            } catch {
                Self.logger.error("a theme or font couldn't be copied: \((error as NSError).code, privacy: .public)")
            }
        }
        for gone in Set(known.keys).subtracting(files.map(\.name)) {
            try? FileManager.default.removeItem(at: copy.appending(path: gone))
            found.hasOtherFiles = true
        }
    }

    // MARK: The cloud

    /// Reading a file is what has its cloud bring it here, and waits until it has, so each has a thread of its own.
    private func download(_ file: URL) {
        guard downloads.withLock({ $0.insert(file).inserted }) else {
            return
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            _ = try? file.readCoordinated()
            self?.downloads.withLock { _ = $0.remove(file) }
            if !file.isOnlyInCloud {
                self?.onDownload()
            }
        }
    }
}
#endif
