#if os(macOS)
import AppKit
import ImageIO
import os
import TransomKit

/// What a file that isn't text shows in its tab: an image, or that Transom can't show it.
final class Picture {
    struct Shown {
        let image: NSImage
        /// In its own pixels.
        let size: NSSize
        let bytes: Int
    }

    enum State {
        case loading
        case shown(Shown)
        case notAnImage
        case failed(String)
    }

    private static let logger = Logger(subsystem: "transom.app", category: "pictures")

    private(set) var state = State.loading
    private let path: String
    private let runner: Runner
    private let onChange: () -> Void
    private var revision: String?
    private var loading: Task<Void, Never>?

    init(path: String, on runner: Runner, onChange: @escaping () -> Void) {
        self.path = path
        self.runner = runner
        self.onChange = onChange
    }

    var shown: Shown? {
        if case let .shown(shown) = state {
            return shown
        }
        return nil
    }

    /// Reads the file, unless what was read of it is still what's there.
    func load() {
        guard loading == nil else {
            return
        }
        loading = Task { [weak self, path, revision, client = runner.client, most = mostBytes] in
            let state: State?
            var found: String?
            do {
                if let file = try await PictureReading.read(path, unlessAt: revision, atMost: most, from: client) {
                    found = file.revision
                    state = await PictureReading.decoded(file.data, atMost: most)
                } else {
                    state = nil
                }
            } catch is CancellationError {
                return
            } catch {
                state = .failed(FailureText.text(for: error))
            }
            self?.finish(state, found)
        }
    }

    /// Room for what's read, and for what it's decoded to.
    private var mostBytes: Int {
        LargeFiles.most(withOpen: runner.files.size) / 4
    }

    private func finish(_ new: State?, _ found: String?) {
        loading = nil
        guard let new else {
            return
        }
        // An image that's here stays when it can't be read again, as without a connection.
        if case .failed = new, shown != nil {
            return
        }
        revision = found
        state = new
        Self.logger.info("read a file that isn't text, an image: \(self.shown != nil, privacy: .public)")
        onChange()
    }

    func close() {
        loading?.cancel()
    }
}

/// Reads an image and decodes it, off the main thread.
nonisolated enum PictureReading {
    struct TooLarge: LocalizedError {
        let size: Int

        var errorDescription: String? {
            let size = size.formatted(.byteCount(style: .file))
            return String(localized: "This file is \(size), which is too large to show.")
        }
    }

    /// How often a file that's being written to is started over.
    private static let tries = 4

    /// All of a file, or nil when it's still as it was at `known`. It has a connection of its own, so that a large
    /// one never holds up what's typed.
    @concurrent
    static func read(
        _ path: String, unlessAt known: String?, atMost most: Int, from client: RunnerClient
    ) async throws -> (data: Data, revision: String)? {
        let first = try await client.readPiece(of: path, from: 0, length: 0)
        guard first.revision != known else {
            return nil
        }
        let copying = try await client.connectForCopying()
        do {
            var file: (data: Data, revision: String)?
            for attempt in 1 ... tries where file == nil {
                do {
                    file = try await readOnce(path, atMost: most, from: copying)
                } catch let error as RunnerError where error.code == .outOfDate && attempt < tries {
                    continue
                }
            }
            await copying.stop()
            return file
        } catch {
            await copying.stop()
            throw error
        }
    }

    private static func readOnce(
        _ path: String, atMost most: Int, from client: RunnerClient
    ) async throws -> (data: Data, revision: String) {
        let first = try await client.readPiece(of: path, from: 0, length: RunnerClient.largestPiece)
        guard first.size <= most else {
            throw TooLarge(size: first.size)
        }
        var data = first.data
        while data.count < first.size {
            try Task.checkCancellation()
            let piece = try await client.readPiece(
                of: path, from: data.count, length: RunnerClient.largestPiece, revision: first.revision
            )
            guard !piece.data.isEmpty else {
                throw CocoaError(.fileReadCorruptFile)
            }
            data += piece.data
        }
        return (data, first.revision)
    }

    /// `most` is for the image's pixels too, since a small file can say that it has any number of them.
    @concurrent
    static func decoded(_ data: Data, atMost most: Int) async -> Picture.State {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source), CGImageSourceGetCount(source) > 0,
              // A PDF is one to ImageIO, but only its first page would show.
              type as String != "com.adobe.pdf",
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0 else {
            return .notAnImage
        }
        let (pixels, isPastAnyNumber) = width.multipliedReportingOverflow(by: height)
        guard !isPastAnyNumber, pixels <= most / 4 else {
            return .failed(String(localized: "This image is \(width) × \(height) pixels, which is too large to show."))
        }
        // An animation keeps its data, and plays from that.
        guard let image = NSImage(data: data) else {
            return .notAnImage
        }
        // The orientation a camera wrote down turns the image on its side.
        let isTurned = (properties[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        let size = isTurned ? NSSize(width: height, height: width) : NSSize(width: width, height: height)
        image.size = size
        return .shown(Picture.Shown(image: image, size: size, bytes: data.count))
    }
}
#endif
