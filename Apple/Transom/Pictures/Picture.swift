#if os(macOS)
import AppKit
import ImageIO
import os
import TransomKit

/// What a file that isn't text shows in its tab: an image, a PDF, or that Transom can't show it.
final class Picture {
    struct Shown {
        let image: NSImage
        /// In its own pixels, or in points for a drawing, which has none.
        let size: NSSize
        var bytes: Int?
        var isDrawing = false
    }

    enum State {
        case loading
        case shown(Shown)
        case pdf(PDFFile)
        case notShowable
        case failed(String)
    }

    private static let logger = Logger(subsystem: "transom.app", category: "pictures")
    private static let moment = Duration.milliseconds(300)

    private(set) var state = State.loading
    /// How much of it has come, in percent, once reading it has taken more than a moment.
    var progress: Int? {
        isSlow ? percent : nil
    }

    private let path: String
    private let runner: Runner
    private let onChange: () -> Void
    private var revision: String?
    private var loading: Task<Void, Never>?
    private var isSlow = false
    private var percent = 0

    init(path: String, on runner: Runner, onChange: @escaping () -> Void) {
        self.path = path
        self.runner = runner
        self.onChange = onChange
    }

    /// Whether there's something of the file to look at.
    var isShown: Bool {
        switch state {
        case .shown, .pdf: true
        case .loading, .notShowable, .failed: false
        }
    }

    /// Reads the file, unless what was read of it is still what's there.
    func load() {
        guard loading == nil else {
            return
        }
        percent = 0
        let reading = FileReading(path: path, most: mostBytes)
        loading = Task { [weak self, revision, client = runner.client] in
            let state: State?
            var found: FileReading.Found?
            do {
                found = try await reading.read(unlessAt: revision, from: client) { [weak self] percent in
                    await self?.took(percent)
                }
                state = if let found { await PictureReading.state(of: found, atMost: reading.most) } else { nil }
            } catch {
                state = .failed(FailureText.text(for: error))
            }
            if !Task.isCancelled {
                self?.finish(state, found?.revision)
            }
        }
        Task { [weak self, loading] in
            try? await Task.sleep(for: Self.moment)
            if let self, self.loading == loading, loading != nil {
                isSlow = true
                onChange()
            }
        }
    }

    /// Room for what's read, and for what it's decoded to.
    private var mostBytes: Int {
        LargeFiles.most(withOpen: runner.files.size) / 4
    }

    private func took(_ percent: Int) {
        guard self.percent != percent else {
            return
        }
        self.percent = percent
        if isSlow {
            onChange()
        }
    }

    private func finish(_ new: State?, _ found: String?) {
        let wasSlow = isSlow
        loading = nil
        isSlow = false
        // What's here stays when it can't be read again, as without a connection.
        var isKept = new == nil
        if case .failed = new, isShown {
            isKept = true
        }
        if let new, !isKept {
            revision = found
            state = new
            Self.logger.info("read a file that isn't text, which can be shown: \(self.isShown, privacy: .public)")
        }
        if !isKept || wasSlow {
            onChange()
        }
    }

    /// Stops reading. What there was of it stays.
    func stop() {
        loading?.cancel()
        loading = nil
        isSlow = false
    }
}

/// Decodes what was read, off the main thread.
nonisolated enum PictureReading {
    @concurrent
    static func state(of found: FileReading.Found, atMost most: Int) async -> Picture.State {
        switch found.kind {
        case .image: await decoded(found.data, atMost: most)
        case .pdf: PDFFile(found.data).map { .pdf($0) } ?? .failed(String(localized: "This PDF can’t be read."))
        case nil: .notShowable
        }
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
            return .notShowable
        }
        let (pixels, isPastAnyNumber) = width.multipliedReportingOverflow(by: height)
        guard !isPastAnyNumber, pixels <= most / 4 else {
            return .failed(String(localized: "This image is \(width) × \(height) pixels, which is too large to show."))
        }
        // An animation keeps its data, and plays from that.
        guard let image = NSImage(data: data) else {
            return .notShowable
        }
        // The orientation a camera wrote down turns the image on its side.
        let isTurned = (properties[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        let size = isTurned ? NSSize(width: height, height: width) : NSSize(width: width, height: height)
        image.size = size
        return .shown(Picture.Shown(image: image, size: size, bytes: data.count))
    }
}
#endif
