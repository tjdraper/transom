import Darwin
import Foundation
import Testing
@testable import Transom

struct OutdatedRunnerTests {
    /// Starts a program that waits, from a copy of its own.
    private func start(_ copy: URL) throws -> Process {
        let process = Process()
        process.executableURL = copy
        process.arguments = ["60"]
        try process.run()
        return process
    }

    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test func aProcessIsKnownByItsCode() throws {
        // Arrange
        let sleep = URL(filePath: "/bin/sleep")
        let process = try start(sleep)
        defer { process.terminate() }

        // Act and assert
        #expect(RunnerProcess.isRunning(sleep, as: process.processIdentifier))
        #expect(!RunnerProcess.isRunning(URL(filePath: "/bin/cat"), as: process.processIdentifier))
    }

    @Test func nothingIsOutdatedWhenItCannotBeTold() throws {
        // Arrange
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let unsigned = folder.appending(path: "transom")
        try Data("unsigned".utf8).write(to: unsigned)

        // Act and assert
        #expect(RunnerProcess.isRunning(unsigned, as: getpid()))
        #expect(RunnerProcess.isRunning(folder.appending(path: "missing"), as: getpid()))
    }

    @Test func onlyARunnerWhoseCopyIsGoneIsReplaced() {
        let helper = "/Applications/Transom.app/Contents/Helpers/transom"
        #expect(RunnerProcess.isReplaced(path: helper, by: helper))
        #expect(RunnerProcess.isReplaced(path: nil, by: helper))
        #expect(RunnerProcess.isReplaced(path: "/Users/sam/.Trash/Transom.app/Contents/Helpers/transom", by: helper))
        #expect(RunnerProcess.isReplaced(path: "/gone/transom", by: helper))
        #expect(!RunnerProcess.isReplaced(path: "/bin/sleep", by: helper))
    }

    @Test func theProcessBehindASocketIsFound() throws {
        // Arrange. A socket's path has little room.
        let path = "/tmp/transom-\(UUID().uuidString.prefix(8)).sock"
        let listener = socket(AF_UNIX, SOCK_STREAM, 0)
        defer {
            close(listener)
            unlink(path)
        }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(path.utf8)) }
        let isBound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(listener, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0
            }
        }
        try #require(isBound && listen(listener, 1) == 0)

        // Act and assert
        #expect(RunnerProcess.id(at: path) == getpid())
        #expect(RunnerProcess.id(at: path + "x") == nil)
    }
}
