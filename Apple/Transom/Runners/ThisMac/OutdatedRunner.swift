#if os(macOS)
import Darwin
import Foundation
import os
import Security
import ServiceManagement

/// Replaces a runner that went on running after its app was replaced. launchd starts the one in the new copy as soon
/// as the old one has stopped, and the runner keeps unsaved edits on disk.
final class OutdatedRunner {
    private static let logger = Logger(subsystem: "transom.app", category: "runner")

    private static let triedKey = "RestartedRunner"

    private let socketPath: String
    private let registration: RunnerRegistration

    init(socketPath: String, registration: RunnerRegistration = RunnerRegistration()) {
        self.socketPath = socketPath
        self.registration = registration
    }

    /// Whether launchd would start another when this one stops.
    var canRestart: Bool {
        registration.refresh()
        return registration.state == .enabled
    }

    /// Call when this Mac's runner is connected.
    func replaceIfNeeded() {
        // One that somebody started by hand is left alone, and so is any while this is a Debug build.
        guard canRestart else {
            Self.logger.notice("the runner isn't checked for being outdated, since launchd doesn't start it")
            return
        }
        let helper = Bundle.main.bundleURL.appending(path: "Contents/Helpers/transom")
        Task { [socketPath] in
            guard let process = await RunnerProcess.at(socketPath) else {
                Self.logger.notice("the runner's process couldn't be found")
                return
            }
            let comparison = await RunnerProcess.compare(process, with: helper)
            let origin = RunnerProcess.origin(of: process, comparedWith: helper)
            Self.logger.notice("""
            compared the runner with this app's: \(comparison.description, privacy: .public), \
            from \(origin.rawValue, privacy: .public)
            """)
            switch comparison {
            case .same:
                UserDefaults.standard.removeObject(forKey: Self.triedKey)
            case .unknown:
                break
            case let .different(running, wanted):
                guard origin != .elsewhere else {
                    return
                }
                // If launchd starts the same old one again, stopping it over and over would be no use.
                let tried = running + " " + wanted
                guard UserDefaults.standard.string(forKey: Self.triedKey) != tried else {
                    Self.logger.notice("the outdated runner was restarted before, which didn't help")
                    return
                }
                UserDefaults.standard.set(tried, forKey: Self.triedKey)
                stop(process)
            }
        }
    }

    /// Stops the runner, whichever it is, and launchd starts this app's.
    func restart() {
        guard canRestart else {
            return
        }
        Task { [socketPath] in
            if let process = await RunnerProcess.at(socketPath) {
                stop(process)
            }
        }
    }

    private func stop(_ process: pid_t) {
        if kill(process, SIGTERM) == 0 {
            Self.logger.notice("stopped the runner, so that launchd starts this app's")
        } else {
            Self.logger.error("the runner couldn't be stopped: \(errno, privacy: .public)")
        }
    }
}

/// It's in every macOS, though no public header has it.
@_silgen_name("csops")
private nonisolated func csops(
    _ process: pid_t, _ operation: UInt32, _ result: UnsafeMutableRawPointer, _ size: Int
) -> Int32

/// What macOS says of the process that answers on a runner's socket.
nonisolated enum RunnerProcess {
    /// How the code that a process runs compares with the code in a file.
    enum Comparison: Equatable, CustomStringConvertible {
        case same
        case different(running: String, wanted: String)
        /// macOS can't tell, so nothing is stopped.
        case unknown

        var description: String {
            switch self {
            case .same: "the same"
            case .different: "different"
            case .unknown: "unknown"
            }
        }
    }

    /// Where the code that a process runs is now.
    enum Origin: String {
        case thisApp = "this app"
        /// Also one that's in the Trash, or that was put aside when this one took its place.
        case anotherApp = "another copy of the app"
        case gone = "a file that's gone"
        case elsewhere = "somewhere else"
    }

    @concurrent
    static func at(_ socketPath: String) async -> pid_t? {
        id(at: socketPath)
    }

    static func origin(of process: pid_t, comparedWith helper: URL) -> Origin {
        origin(ofPath: path(of: process), comparedWith: helper.path(percentEncoded: false))
    }

    static func origin(ofPath path: String?, comparedWith helper: String) -> Origin {
        guard let path, FileManager.default.fileExists(atPath: path) || path == helper else {
            return .gone
        }
        if path == helper {
            return .thisApp
        }
        return path.hasSuffix(".app/Contents/Helpers/transom") ? .anotherApp : .elsewhere
    }

    static func id(at socketPath: String) -> pid_t? {
        let connection = socket(AF_UNIX, SOCK_STREAM, 0)
        guard connection >= 0 else {
            return nil
        }
        defer { close(connection) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(socketPath.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            return nil
        }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        let isConnected = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(connection, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0
            }
        }
        var process: pid_t = 0
        var size = socklen_t(MemoryLayout<pid_t>.size)
        guard isConnected, getsockopt(connection, SOL_LOCAL, LOCAL_PEERPID, &process, &size) == 0, process > 0 else {
            return nil
        }
        return process
    }

    /// By their signatures, since test builds share a version.
    @concurrent
    static func compare(_ process: pid_t, with file: URL) async -> Comparison {
        let wanted = codeHashes(of: file)
        guard let running = codeHash(of: process), !wanted.isEmpty else {
            return .unknown
        }
        return wanted.contains(running) ? .same : .different(running: running, wanted: wanted.joined(separator: " "))
    }

    /// From the kernel, which has it for as long as the process runs. Security's functions look for the file
    /// instead, and can't say anything once it has been deleted.
    private static func codeHash(of process: pid_t) -> String? {
        var hash = [UInt8](repeating: 0, count: 20)
        guard csops(process, codeDirectoryHash, &hash, hash.count) == 0 else {
            return nil
        }
        return text(of: hash)
    }

    // CS_OPS_CDHASH, from the kernel's sys/codesign.h.
    private static let codeDirectoryHash: UInt32 = 5

    private static func text(of hash: some Sequence<UInt8>) -> String {
        hash.map { String(format: "%02x", $0) }.joined()
    }

    /// A file has code for each kind of processor, with a signature of its own. Asked for just one, macOS doesn't
    /// always give that of the code that runs here.
    private static func codeHashes(of file: URL) -> [String] {
        [CPU_TYPE_ARM64, CPU_TYPE_X86_64].compactMap { processor in
            let attributes = [kSecCodeAttributeArchitecture: processor] as CFDictionary
            var code: SecStaticCode?
            var information: CFDictionary?
            guard SecStaticCodeCreateWithPathAndAttributes(file as CFURL, [], attributes, &code) == errSecSuccess,
                  let code, SecCodeCopySigningInformation(code, [], &information) == errSecSuccess,
                  let hash = (information as? [CFString: Any])?[kSecCodeInfoUnique] as? Data else {
                return nil
            }
            return text(of: hash)
        }
    }

    private static func path(of process: pid_t) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(process, &buffer, UInt32(buffer.count))
        return length > 0 ? String(bytes: buffer.prefix(Int(length)), encoding: .utf8) : nil
    }
}
#endif
