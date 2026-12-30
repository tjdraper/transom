import Darwin
import Foundation
import Testing
@testable import Transom

struct OutdatedRunnerTests {
    /// Starts a copy of `cat`, which waits for more once it has given back what it got.
    private func start(_ copy: URL) throws -> Process {
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = copy
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        // It still reads its own file while it starts, so nothing is moved before it answers.
        try input.fileHandleForWriting.write(contentsOf: Data("a".utf8))
        try #require(try output.fileHandleForReading.read(upToCount: 1) == Data("a".utf8))
        return process
    }

    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// macOS stops a copy of its own programs, unless that has a signature of its own.
    private func copy(_ program: String, to place: URL) throws {
        try FileManager.default.createDirectory(
            at: place.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try FileManager.default.copyItem(at: URL(filePath: program), to: place)
        let signing = Process()
        signing.executableURL = URL(filePath: "/usr/bin/codesign")
        signing.arguments = ["--force", "--sign", "-", place.path(percentEncoded: false)]
        signing.standardError = FileHandle.nullDevice
        try signing.run()
        signing.waitUntilExit()
        try #require(signing.terminationStatus == 0)
    }

    /// What becomes of the copy that a process was started from.
    enum Fate: CaseIterable {
        case stays, moved, deleted, replaced
    }

    @Test(arguments: Fate.allCases)
    func aProcessIsKnownByItsCode(_ fate: Fate) async throws {
        // Arrange
        let made = try folder()
        defer { try? FileManager.default.removeItem(at: made) }
        // The kernel's paths have no links in them.
        let folder = URL(filePath: try #require(made.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath))
        let files = FileManager.default
        let copy = folder.appending(path: "Transom.app/Contents/Helpers/transom")
        let other = folder.appending(path: "Transom 2.app/Contents/Helpers/transom")
        let same = folder.appending(path: "same"), different = folder.appending(path: "different")
        try self.copy("/bin/cat", to: copy)
        try self.copy("/bin/sleep", to: different)
        try files.copyItem(at: copy, to: same)
        try files.createDirectory(at: other.deletingLastPathComponent(), withIntermediateDirectories: true)
        let process = try start(copy)
        defer { process.terminate() }

        // Act
        switch fate {
        case .stays: break
        case .moved: try files.moveItem(at: copy, to: other)
        case .deleted: try files.removeItem(at: copy)
        case .replaced:
            try files.removeItem(at: copy)
            try files.copyItem(at: different, to: copy)
        }

        // Assert
        let running = process.processIdentifier
        #expect(await RunnerProcess.compare(running, with: same) == .same)
        guard case .different = await RunnerProcess.compare(running, with: different) else {
            Issue.record("it's taken for other code")
            return
        }
        let origin = RunnerProcess.origin(of: running, comparedWith: copy)
        switch fate {
        case .stays: #expect(origin == .thisApp)
        case .moved: #expect(origin == .anotherApp)
        case .deleted: #expect(origin == .gone)
        case .replaced: #expect(origin == .gone || origin == .thisApp)
        }
    }

    @Test func nothingIsOutdatedWhenItCannotBeTold() async throws {
        // Arrange
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let unsigned = folder.appending(path: "transom")
        try Data("unsigned".utf8).write(to: unsigned)

        // Act and assert
        #expect(await RunnerProcess.compare(getpid(), with: unsigned) == .unknown)
        #expect(await RunnerProcess.compare(getpid(), with: folder.appending(path: "missing")) == .unknown)
    }

    @Test func oneThatSomebodyStartedByHandIsFromElsewhere() {
        let helper = "/Applications/Transom.app/Contents/Helpers/transom"
        #expect(RunnerProcess.origin(ofPath: helper, comparedWith: helper) == .thisApp)
        #expect(RunnerProcess.origin(ofPath: nil, comparedWith: helper) == .gone)
        #expect(RunnerProcess.origin(ofPath: "/gone/transom", comparedWith: helper) == .gone)
        #expect(RunnerProcess.origin(ofPath: "/bin/sleep", comparedWith: helper) == .elsewhere)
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
