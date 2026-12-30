import AppKit
import Testing
@testable import Transom
import UniformTypeIdentifiers

struct PictureTests {
    private static let plenty = 100_000_000

    private func png(width: Int, height: Int) throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }

    @Test func anImageIsShownInItsOwnPixels() async throws {
        // Arrange
        let data = try png(width: 30, height: 20)

        // Act
        let state = await PictureReading.decoded(data, atMost: Self.plenty)

        // Assert
        guard case let .shown(shown) = state else {
            Issue.record("it isn't shown")
            return
        }
        #expect(shown.size == NSSize(width: 30, height: 20) && shown.bytes == data.count)
    }

    @Test func nothingIsDrawnOutsideAnImage() throws {
        // Arrange
        let view = CheckeredView(frame: NSRect(x: 0, y: 0, width: 24, height: 24))
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 60, pixelsHigh: 60, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        let context = try #require(NSGraphicsContext(bitmapImageRep: bitmap))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context

        // Act
        view.draw(NSRect(x: 30, y: 30, width: 20, height: 20))
        view.draw(.null)
        let before = bitmap.colorAt(x: 10, y: 50)?.alphaComponent
        view.draw(NSRect(x: -10, y: -10, width: 60, height: 60))

        // Assert
        #expect(before == 0 && bitmap.colorAt(x: 10, y: 50)?.alphaComponent == 1)
    }

    @Test func anythingElseIsNotAnImage() async {
        for data in [Data(), Data([0, 1, 2, 3]), Data("%PDF-1.4\n\0".utf8)] {
            guard case .notShowable = await PictureReading.decoded(data, atMost: Self.plenty) else {
                Issue.record("it's taken for an image")
                return
            }
        }
    }

    @Test func anImageWithTooManyPixelsIsRefused() async throws {
        guard case .failed = await PictureReading.decoded(try png(width: 100, height: 100), atMost: 1000) else {
            Issue.record("it isn't refused")
            return
        }
    }

    @Test func aFileThatWouldRunIsNeverOpened() throws {
        let preview = URL(filePath: "/System/Applications/Preview.app")
        let running = try ["command", "scpt", "terminal", "webloc", "inetloc", "app", "jar", "sh"].map {
            try #require(UTType(filenameExtension: $0))
        }
        for type in running + [.unixExecutable, .executable] {
            #expect(OpeningElsewhere.way(type: type, app: preview, isHere: true) == .finder, "\(type)")
            #expect(OpeningElsewhere.way(type: type, app: preview, isHere: false) == .none, "\(type)")
        }
        let terminal = URL(filePath: "/System/Applications/Utilities/Terminal.app")
        #expect(OpeningElsewhere.way(type: .data, app: terminal, isHere: true) == .finder)
        #expect(OpeningElsewhere.way(type: nil, app: preview, isHere: true) == .finder)
        #expect(OpeningElsewhere.way(type: .pdf, app: nil, isHere: true) == .finder)
        #expect(OpeningElsewhere.way(type: .pdf, app: preview, isHere: true) == .app(preview))
    }

    @Test func aCopyIsLockedAndMarkedAsADownload() throws {
        // Arrange
        let copy = FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString).pdf")
        try Data("%PDF".utf8).write(to: copy)
        defer { try? FileManager.default.removeItem(at: copy) }

        // Act
        try OpeningElsewhere.protect(copy)

        // Assert
        let values = try URL(filePath: copy.path(percentEncoded: false)).resourceValues(
            forKeys: [.quarantinePropertiesKey]
        )
        #expect(values.quarantineProperties != nil)
        #expect(!FileManager.default.isWritableFile(atPath: copy.path(percentEncoded: false)))
    }
}
