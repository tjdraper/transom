import AppKit
import Network
import Synchronization
import Testing
@testable import Transom
import TransomKit

struct SVGDrawingTests {
    private static let start = #"<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" "#

    private func drawn(_ text: String, scale: CGFloat = 1) async -> SVGDrawing.Drawn? {
        guard case let .drawn(drawn) = await SVGDrawing.draw(DocumentText(text), scale: scale) else {
            return nil
        }
        return drawn
    }

    /// The color in the middle.
    private func color(_ drawn: SVGDrawing.Drawn) -> NSColor? {
        NSBitmapImageRep(cgImage: drawn.image).colorAt(x: drawn.image.width / 2, y: drawn.image.height / 2)
    }

    @Test func itIsDrawnWithEnoughPixels() async throws {
        // Act
        let text = Self.start + #"viewBox="0 0 20 40"><rect width="20" height="40" fill="red"/></svg>"#
        let drawn = try #require(await drawn(text, scale: 3))

        // Assert
        #expect(drawn.size == CGSize(width: 20, height: 40))
        #expect(drawn.image.width == 60 && drawn.image.height == 120)
        #expect((color(drawn)?.redComponent ?? 0) > 0.9)
    }

    @Test func theFirstLineCanNameAnotherEncoding() async {
        let text = #"<?xml version="1.0" encoding="UTF-16"?>"# + Self.start + #"width="9" height="9"/>"#
        #expect(await drawn(text) != nil)
    }

    @Test func whatIsHalfTypedCannotBeDrawn() async {
        for text in ["", "<svg", "plain", Self.start + #"width="10" hei"#] {
            guard case .unreadable = await SVGDrawing.draw(DocumentText(text), scale: 1) else {
                Issue.record("it's drawn: \(text)")
                return
            }
        }
    }

    @Test func aSizeCannotBeTooLargeToDraw() async throws {
        let text = Self.start + #"width="1000000000" height="1000000000"/>"#
        let drawn = try #require(await drawn(text, scale: 40))
        #expect(drawn.image.width <= 4001 && drawn.size.width <= 16000)
    }

    @Test func itCannotReadAFileOrTheNetwork() async throws {
        // Arrange
        let blue = NSImage(size: NSSize(width: 10, height: 10), flipped: false) { rect in
            NSColor.blue.setFill()
            rect.fill()
            return true
        }
        let picture = FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString).tiff")
        try #require(blue.tiffRepresentation).write(to: picture)
        defer { try? FileManager.default.removeItem(at: picture) }
        let connections = Mutex(0)
        let listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { connection in
            connections.withLock { $0 += 1 }
            connection.cancel()
        }
        await withCheckedContinuation { ready in
            listener.stateUpdateHandler = { state in
                if case .ready = state {
                    ready.resume()
                }
            }
            listener.start(queue: .global())
        }
        defer { listener.cancel() }
        let address = "http://127.0.0.1:\(listener.port?.rawValue ?? 0)"
        let path = picture.path(percentEncoded: false)
        let naming = [
            #"<image width="100" height="100" xlink:href="file://\#(path)"/>"#,
            #"<image width="100" height="100" href="\#(path)"/>"#,
            #"<image width="100" height="100" href="\#(address)/a" xlink:href="\#(address)/b"/>"#,
            #"<use xlink:href="\#(address)/c#d"/>"#,
            "<style>@import url('\(address)/e'); rect { fill: url('\(address)/f#g') }</style>",
            #"<script href="\#(address)/h">fetch("\#(address)/i")</script>"#,
        ]

        // Act and assert
        for name in naming {
            let text = #"<!DOCTYPE svg PUBLIC "x" "\#(address)/j">"# + Self.start
                + #"width="100" height="100" onload="fetch('\#(address)/k')">\#(name)</svg>"#
            let drawn = try #require(await drawn(text), "\(name)")
            #expect((color(drawn)?.blueComponent ?? 0) < 0.9 || (color(drawn)?.redComponent ?? 0) > 0.5, "\(name)")
        }
        let entity = #"<!DOCTYPE svg [<!ENTITY a SYSTEM "\#(address)/l">]>"# + Self.start
            + #"width="100" height="100"><text y="50">&a;</text></svg>"#
        _ = await drawn(entity)
        try await Task.sleep(for: .milliseconds(200))
        #expect(connections.withLock { $0 } == 0)
    }

    @Test func aDrawingThatTakesTooLongIsLeftBehind() async {
        // Arrange. Slow enough to be late for the limit, and still soon done.
        let shapes = String(repeating: #"<circle cx="50" cy="50" r="40" opacity="0.5"/>"#, count: 60000)

        // Act
        let outcome = await SVGDrawing.draw(
            DocumentText(Self.start + #"width="100" height="100">\#(shapes)</svg>"#), scale: 4, within: .milliseconds(1)
        )

        // Assert
        guard case .tooSlow = outcome else {
            Issue.record("it's waited for")
            return
        }
    }
}
