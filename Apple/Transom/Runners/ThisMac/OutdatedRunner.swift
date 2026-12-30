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

    private let socketPath: String
    private let registration: RunnerRegistration
    // Once each time the app opens. If that didn't help, it wouldn't the next time either.
    private var hasStoppedOne = false

    init(socketPath: String, registration: RunnerRegistration = RunnerRegistration()) {
        self.socketPath = socketPath
        self.registration = registration
    }

    /// Call when this Mac's runner is connected.
    func replaceIfNeeded() {
        registration.refresh()
        // One that somebody started by hand is left alone, and so is any while this is a Debug build.
        guard !hasStoppedOne, registration.state == .enabled else {
            return
        }
        let helper = Bundle.main.bundleURL.appending(path: "Contents/Helpers/transom")
        Task { [socketPath] in
            guard let process = await RunnerProcess.outdated(at: socketPath, comparedWith: helper),
                  !hasStoppedOne else {
                return
            }
            hasStoppedOne = true
            Self.logger.info("the runner is from a copy of the app that was replaced, so it's restarted")
            if kill(process, SIGTERM) != 0 {
                Self.logger.error("the old runner couldn't be stopped: \(errno, privacy: .public)")
            }
        }
    }
}

/// What macOS says of the process that answers on a runner's socket.
nonisolated enum RunnerProcess {
    /// The one that's there, when it isn't the runner at `helper`, and was in a copy of the app that's gone.
    @concurrent
    static func outdated(at socketPath: String, comparedWith helper: URL) async -> pid_t? {
        guard let process = id(at: socketPath), !isRunning(helper, as: process) else {
            return nil
        }
        return isReplaced(path: path(of: process), by: helper.path(percentEncoded: false)) ? process : nil
    }

    /// launchd would start a runner in another copy of the app that's still there again, so stopping it is no use.
    static func isReplaced(path: String?, by helper: String) -> Bool {
        guard let path, path != helper, !path.contains("/.Trash") else {
            return true
        }
        return !FileManager.default.fileExists(atPath: path)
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

    /// Whether a process runs exactly the code in a file. By its signature, since test builds share a version. When
    /// macOS can't tell what's in the file, it counts as the same, so nothing is stopped.
    static func isRunning(_ file: URL, as process: pid_t) -> Bool {
        let hashes = codeHashes(of: file)
        guard !hashes.isEmpty else {
            return true
        }
        var requirement: SecRequirement?
        var running: SecCode?
        let attributes = [kSecGuestAttributePid: process] as CFDictionary
        let wanted = hashes.map { "cdhash H\"\($0)\"" }.joined(separator: " or ")
        guard SecRequirementCreateWithString(wanted as CFString, [], &requirement) == errSecSuccess,
              SecCodeCopyGuestWithAttributes(nil, attributes, [], &running) == errSecSuccess, let running else {
            return true
        }
        return SecCodeCheckValidity(running, [], requirement) == errSecSuccess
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
            return hash.map { String(format: "%02x", $0) }.joined()
        }
    }

    private static func path(of process: pid_t) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(process, &buffer, UInt32(buffer.count))
        return length > 0 ? String(bytes: buffer.prefix(Int(length)), encoding: .utf8) : nil
    }
}
#endif
