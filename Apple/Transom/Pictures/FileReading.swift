#if os(macOS)
import CoreGraphics
import Foundation
import ImageIO
import TransomKit
import UniformTypeIdentifiers

/// Reads a file that isn't text: its beginning first, which says what it is, and all of it only when it can be
/// shown.
nonisolated struct FileReading {
    enum Kind: Equatable {
        case image, pdf
    }

    /// What was read, at a revision.
    struct Found {
        let revision: String
        /// Nil when it's neither kind, and then there's no data either.
        let kind: Kind?
        var data = Data()
    }

    struct TooLarge: LocalizedError {
        let size: Int

        var errorDescription: String? {
            let size = size.formatted(.byteCount(style: .file))
            return String(localized: "This file is \(size), which is too large to show.")
        }
    }

    /// Reads a part of the file, as it was at a revision when one is given.
    typealias ReadPiece = @Sendable (_ offset: Int, _ length: Int, _ revision: String?) async throws -> FilePiece

    /// Enough to tell any kind by, and most icons are no larger.
    static let beginning = 64 << 10
    // A runner closes a connection that has too much waiting for it.
    private static let piecesAtOnce = 8
    /// How often a file that's being written to is started over.
    private static let tries = 4

    let path: String
    let most: Int

    /// Nil when the file is still as it was at `known`. `report` hears how much has come, in percent.
    @concurrent
    func read(
        unlessAt known: String?, from client: RunnerClient, report: @escaping @Sendable (Int) async -> Void
    ) async throws -> Found? {
        let path = path
        let first = try await client.readPiece(of: path, from: 0, length: Self.beginning)
        guard first.revision != known else {
            return nil
        }
        if let found = try whole(first) {
            return found
        }
        // A connection of its own, so that a large file never holds up what's typed.
        let copying = try await client.connectForCopying()
        let found: Found
        do {
            found = try await rest(after: first, report: report) { offset, length, revision in
                try await copying.readPiece(of: path, from: offset, length: length, revision: revision)
            }
        } catch {
            await copying.stop()
            throw error
        }
        await copying.stop()
        return found
    }

    /// What there is to say once the beginning is here, or nil when the rest is needed.
    private func whole(_ first: FilePiece) throws -> Found? {
        let isWhole = first.data.count >= first.size
        guard let kind = Self.kind(of: first.data, isWhole: isWhole, path: path) else {
            return Found(revision: first.revision, kind: nil)
        }
        guard first.size <= most else {
            throw TooLarge(size: first.size)
        }
        return isWhole ? Found(revision: first.revision, kind: kind, data: first.data) : nil
    }

    /// Reads the rest, and starts over when the file changes meanwhile.
    func rest(
        after first: FilePiece, pieceSize: Int = RunnerClient.largestPiece,
        report: @escaping @Sendable (Int) async -> Void, read: @escaping ReadPiece
    ) async throws -> Found {
        var first = first
        for attempt in 1 ... Self.tries {
            do {
                if let found = try whole(first) {
                    return found
                }
                let data = try await Self.all(after: first, pieceSize, report, read)
                return Found(
                    revision: first.revision, kind: Self.kind(of: first.data, isWhole: false, path: path), data: data
                )
            } catch let error as RunnerError where error.code == .outOfDate && attempt < Self.tries {
                first = try await read(0, Self.beginning, nil)
            }
        }
        throw CocoaError(.fileReadUnknown)
    }

    private static func all(
        after first: FilePiece, _ pieceSize: Int, _ report: @Sendable (Int) async -> Void, _ read: @escaping ReadPiece
    ) async throws -> Data {
        try await withThrowingTaskGroup(of: (offset: Int, data: Data).self) { group in
            var data = first.data
            var early: [Int: Data] = [:]
            var next = data.count
            func ask() {
                let offset = next, length = min(pieceSize, first.size - next)
                guard length > 0 else {
                    return
                }
                next += length
                group.addTask {
                    let piece = try await read(offset, length, first.revision)
                    guard piece.data.count == length else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    return (offset, piece.data)
                }
            }
            (0 ..< piecesAtOnce).forEach { _ in ask() }
            var arrived = data.count
            while let piece = try await group.next() {
                try Task.checkCancellation()
                early[piece.offset] = piece.data
                arrived += piece.data.count
                while let following = early.removeValue(forKey: data.count) {
                    data += following
                }
                ask()
                await report(arrived * 100 / first.size)
            }
            return data
        }
    }

    /// What a file is by how it begins. Its name counts only for a kind of image that nothing marks as one.
    static func kind(of beginning: Data, isWhole: Bool, path: String) -> Kind? {
        let source = CGImageSourceCreateIncremental(nil)
        CGImageSourceUpdateData(source, beginning as CFData, isWhole)
        if let type = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }), !type.conforms(to: .pdf) {
            return .image
        }
        // Readers allow for something in front of it.
        if beginning.prefix(1024).firstRange(of: Data("%PDF-".utf8)) != nil {
            return .pdf
        }
        let named = UTType(filenameExtension: URL(filePath: path).pathExtension)
        return !beginning.isEmpty && named?.conforms(to: .image) == true ? .image : nil
    }
}
#endif
