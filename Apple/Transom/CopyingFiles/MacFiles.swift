#if os(macOS)
import Darwin
import Foundation
import Synchronization
import TransomKit

/// This Mac's files, as the app itself reads and writes them for a person who dragged, pasted, or chose
/// them.
nonisolated final class MacFiles: CopyEnd {
    private struct Written {
        let path: String
        var size: Int
    }

    let computer = Runner.thisMacID
    let hasTrash = true

    // Where files are written before they're put in place, for each folder they're for.
    private let staging = Mutex<[String: String]>([:])
    private let written = Mutex<[String: Written]>([:])
    /// Moves what's at a path to the trash, and gives where it is now.
    private let trash: @Sendable (String) throws -> String

    init(trash: @escaping @Sendable (String) throws -> String = MacFiles.moveToTrash) {
        self.trash = trash
    }

    static func realPath(_ path: String) -> String {
        guard let real = realpath(path, nil) else {
            return path
        }
        defer { free(real) }
        return String(cString: real)
    }

    func resolved(_ path: String) -> String {
        Self.realPath(path)
    }

    // MARK: Reading

    @concurrent
    func look(at path: String) async throws -> FileDetails {
        let info = try Self.status(of: path)
        let details = try Self.details(nil, at: path, info)
        guard details.kind == "folder" else {
            return details
        }
        let entries = try Self.names(in: path).map { name in
            let path = path.appendingPathComponent(name)
            do {
                return try Self.details(name, at: path, Self.status(of: path))
            } catch let error as RunnerError {
                return FileDetails(name: name, kind: "other", error: error)
            }
        }
        return FileDetails(kind: details.kind, revision: details.revision, entries: entries)
    }

    @concurrent
    func read(_ path: String, from offset: Int, length: Int, revision: String) async throws -> Data {
        let file = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else {
            throw Self.failure()
        }
        defer { close(file) }
        try Self.check(file, is: revision)
        var data = Data(count: length)
        let count = data.withUnsafeMutableBytes { pread(file, $0.baseAddress, length, off_t(offset)) }
        guard count >= 0 else {
            throw Self.failure()
        }
        try Self.check(file, is: revision)
        return data.prefix(count)
    }

    private static func check(_ file: Int32, is revision: String) throws {
        var info = stat()
        guard fstat(file, &info) == 0 else {
            throw failure()
        }
        if Self.revision(of: info) != revision {
            throw RunnerError(code: .outOfDate, message: String(localized: "It has changed since."))
        }
    }

    private static func names(in folder: String) throws -> [String] {
        do {
            return try FileManager.default.contentsOfDirectory(atPath: folder)
        } catch {
            throw RunnerError(code: .unreadable, message: String(localized: "The folder can’t be read."))
        }
    }

    private static func status(of path: String) throws -> stat {
        var info = stat()
        guard lstat(path, &info) == 0 else {
            throw failure()
        }
        return info
    }

    /// It changes whenever the file does, even when a program puts back the time it was written to.
    private static func revision(of info: stat) -> String {
        let written = info.st_mtimespec, changed = info.st_ctimespec
        return [
            Int(info.st_dev), Int(info.st_ino), Int(info.st_size), written.tv_sec, written.tv_nsec, changed.tv_sec,
            changed.tv_nsec,
        ].map(String.init).joined(separator: "-")
    }

    private static func details(_ name: String?, at path: String, _ info: stat) throws -> FileDetails {
        let revision = revision(of: info)
        switch info.st_mode & S_IFMT {
        case S_IFREG:
            return FileDetails(
                name: name, kind: "file", revision: revision, size: Int(info.st_size),
                modifiedAt: FileTime(seconds: info.st_mtimespec.tv_sec, nanoseconds: info.st_mtimespec.tv_nsec),
                executable: info.st_mode & S_IXUSR != 0
            )
        case S_IFDIR:
            return FileDetails(name: name, kind: "folder", revision: revision)
        case S_IFLNK:
            do {
                let target = try FileManager.default.destinationOfSymbolicLink(atPath: path)
                return FileDetails(name: name, kind: "link", revision: revision, target: target)
            } catch {
                throw RunnerError(code: .unreadable, message: String(localized: "The link can’t be read."))
            }
        default:
            return FileDetails(name: name, kind: "other", revision: revision)
        }
    }
}

// MARK: - Writing

nonisolated extension MacFiles {
    @concurrent
    func makeFolder(at path: String, _ placement: Placement) async throws {
        try place(at: path, placement) { mkdir(path, 0o777) }
    }

    @concurrent
    func makeLink(at path: String, to target: String, _ placement: Placement) async throws {
        try place(at: path, placement) { symlink(target, path) }
    }

    @concurrent
    func write(_ data: Data, of copyID: String, in folder: String, at offset: Int) async throws {
        let known = written.withLock { $0[copyID] }
        let copy = try known ?? Written(
            path: stagingFolder(for: folder).appendingPathComponent(".transom-" + copyID), size: 0
        )
        guard offset == 0 || offset == copy.size else {
            throw RunnerError(code: .invalidParams, message: String(localized: "The parameters aren’t right."))
        }
        let start = offset == 0 ? O_CREAT | O_TRUNC : 0
        let file = open(copy.path, O_WRONLY | O_NOFOLLOW | O_CLOEXEC | start, 0o666)
        guard file >= 0 else {
            throw Self.failure()
        }
        defer { close(file) }
        written.withLock { $0[copyID] = Written(path: copy.path, size: offset + data.count) }
        try data.withUnsafeBytes { bytes in
            var done = 0
            while done < bytes.count {
                let rest = UnsafeRawBufferPointer(rebasing: bytes[done...])
                let count = pwrite(file, rest.baseAddress, rest.count, off_t(offset + done))
                guard count >= 0 else {
                    throw Self.failure()
                }
                done += count
            }
        }
    }

    @concurrent
    func put(_ copyID: String, at path: String, as details: FileDetails, _ placement: Placement) async throws {
        guard let copy = written.withLock({ $0[copyID] }), copy.size == details.size ?? 0 else {
            throw RunnerError(code: .invalidParams, message: String(localized: "The parameters aren’t right."))
        }
        if details.executable == true {
            let mode = try Self.status(of: copy.path).st_mode
            // Whoever can read it can run it.
            guard chmod(copy.path, mode | (mode & 0o444) >> 2) == 0 else {
                throw Self.failure()
            }
        }
        if let time = details.modifiedAt {
            let modified = timespec(tv_sec: time.seconds, tv_nsec: time.nanoseconds)
            guard utimensat(AT_FDCWD, copy.path, [modified, modified], 0) == 0 else {
                throw Self.failure()
            }
        }
        try place(at: path, placement) { Self.rename(copy.path, to: path) }
        written.withLock { $0[copyID] = nil }
    }

    /// Never happens on this Mac's side: a file from here goes to a runner.
    @concurrent
    func duplicate(_: String, to _: String, _: Placement) async throws {
        throw RunnerError(code: .methodNotFound, message: String(localized: "The parameters aren’t right."))
    }

    @concurrent
    func finish() async {
        for copy in written.withLock({ $0.values.map(\.path) }) {
            unlink(copy)
        }
        for (folder, staged) in staging.withLock({ $0 }) where folder != staged {
            // It only has what was half-written.
            try? FileManager.default.removeItem(atPath: staged)
        }
    }

    /// Runs `make`, which never replaces anything, once what's to be replaced is in the trash.
    private func place(at path: String, _ placement: Placement, _ make: () -> Int32) throws {
        var trashed: String?
        if let wanted = placement.replace, let there = try? Self.status(of: path) {
            guard Self.revision(of: there) == wanted else {
                throw RunnerError(code: .outOfDate, message: String(localized: "It has changed since."))
            }
            trashed = try trash(path)
        }
        guard make() != 0 else {
            return
        }
        let failure = Self.failure()
        if let trashed {
            _ = Self.rename(trashed, to: path)
        }
        throw failure
    }

    static func moveToTrash(_ path: String) throws -> String {
        var trashed: NSURL?
        do {
            try FileManager.default.trashItem(at: URL(filePath: path), resultingItemURL: &trashed)
        } catch {
            throw RunnerError(
                code: .noTrash, message: String(localized: "What’s there couldn’t be moved to the Trash.")
            )
        }
        return trashed?.path ?? ""
    }

    /// Never replaces anything, which some disks can't promise by themselves.
    private static func rename(_ path: String, to destination: String) -> Int32 {
        let result = renamex_np(path, destination, UInt32(RENAME_EXCL))
        guard result != 0, errno == ENOTSUP || errno == EINVAL else {
            return result
        }
        // An empty file of its own is then all that a plain rename can replace.
        let claimed = open(destination, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard claimed >= 0 else {
            return claimed
        }
        close(claimed)
        guard Darwin.rename(path, destination) != 0 else {
            return 0
        }
        let reason = errno
        unlink(destination)
        errno = reason
        return -1
    }

    /// A folder on the same disk that nobody looks in, or the one the files are for when there's none.
    private func stagingFolder(for folder: String) throws -> String {
        try staging.withLock { known in
            if let staged = known[folder] {
                return staged
            }
            let made = try? FileManager.default.url(
                for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: URL(filePath: folder), create: true
            )
            let disk = try Self.status(of: Self.realPath(folder)).st_dev
            if let made {
                let path = made.path(percentEncoded: false)
                if try Self.status(of: path).st_dev == disk {
                    known[folder] = path
                    return path
                }
                try? FileManager.default.removeItem(at: made)
            }
            known[folder] = folder
            return folder
        }
    }

    private static func failure() -> RunnerError {
        switch errno {
        case ENOENT: RunnerError(code: .notFound, message: String(localized: "It’s no longer there."))
        case EEXIST: RunnerError(code: .alreadyExists, message: String(localized: "Something is already there."))
        case ENOSPC, EDQUOT: RunnerError(code: .writeFailed, message: String(localized: "The disk is full."))
        case EACCES, EPERM:
            RunnerError(code: .unreadable, message: String(localized: "This Mac doesn’t let Transom use it."))
        case let other: RunnerError(code: .internalError, message: String(cString: strerror(other)))
        }
    }
}
#endif
