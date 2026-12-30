import Foundation
import Synchronization
import Testing
@testable import Transom
import TransomKit

/// A file on a pretend runner, which can change while it's read.
private final class PretendFile: Sendable {
    private struct Contents {
        var data: Data
        var revision = 1
        var asked: [Int] = []
        var changesAt: Int?
    }

    private let contents: Mutex<Contents>

    init(_ data: Data, changingAt offset: Int? = nil) {
        contents = Mutex(Contents(data: data, changesAt: offset))
    }

    var asked: [Int] {
        contents.withLock(\.asked)
    }

    func read(_ offset: Int, _ length: Int, _ revision: String?) async throws -> FilePiece {
        // The later pieces come first.
        try await Task.sleep(for: .microseconds(max(0, 3000 - offset / 100)))
        return try contents.withLock { file in
            file.asked.append(offset)
            if file.changesAt == offset {
                file.changesAt = nil
                file.revision += 1
                file.data.append(7)
            }
            let current = "r_\(file.revision)"
            guard revision == nil || revision == current else {
                throw RunnerError(code: .outOfDate, message: "")
            }
            let end = min(offset + length, file.data.count)
            return FilePiece(data: file.data.subdata(in: offset ..< end), size: file.data.count, revision: current)
        }
    }
}

struct FileReadingTests {
    private static let pdf = Data("%PDF-1.7\n".utf8) + Data((0 ..< 300_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })

    private func read(_ file: PretendFile, _ path: String = "/a.pdf", most: Int = 1_000_000) async throws
        -> (found: FileReading.Found, percents: [Int]) {
        let percents = Mutex<[Int]>([])
        let first = try await file.read(0, FileReading.beginning, nil)
        let found = try await FileReading(path: path, most: most).rest(
            after: first, pieceSize: 10_000, report: { percent in percents.withLock { $0.append(percent) } },
            read: file.read
        )
        return (found, percents.withLock { $0 })
    }

    @Test func allOfItArrivesInOrder() async throws {
        // Act
        let (found, percents) = try await read(PretendFile(Self.pdf))

        // Assert
        #expect(found.data == Self.pdf && found.kind == .pdf && found.revision == "r_1")
        #expect(percents == percents.sorted() && percents.last == 100 && percents.count == 24)
    }

    @Test func aFileThatChangesIsReadAgain() async throws {
        // Act
        let (found, _) = try await read(PretendFile(Self.pdf, changingAt: 115_536))

        // Assert
        #expect(found.data == Self.pdf + [7] && found.revision == "r_2")
    }

    @Test func onlyTheBeginningIsReadOfWhatCannotBeShown() async throws {
        // Arrange
        let other = PretendFile(Data(repeating: 0, count: 500_000))
        let large = PretendFile(Self.pdf)

        // Act and assert
        #expect(try await read(other, "/a.bin").found.kind == nil)
        #expect(other.asked == [0])
        await #expect(throws: FileReading.TooLarge.self) { try await read(large, most: 200_000) }
        #expect(large.asked == [0])
    }

    @Test func aFileIsWhatItsBytesSay() {
        // Arrange
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13]) + Data("IHDR".utf8)
            + Data(repeating: 1, count: 100)
        func kind(_ data: Data, _ path: String) -> FileReading.Kind? {
            FileReading.kind(of: data, isWhole: false, path: path)
        }

        // Act and assert
        #expect(kind(png, "/a.pdf") == .image)
        #expect(kind(Self.pdf.prefix(5000), "/a.png") == .pdf)
        #expect(kind(Data([0, 1, 2, 3]), "/a.zip") == nil)
        #expect(kind(Data([0, 1, 2, 3]), "/a.tga") == .image)
        #expect(kind(Data(), "/a.png") == nil)
    }
}
