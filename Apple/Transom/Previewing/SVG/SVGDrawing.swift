#if os(macOS)
import AppKit
import TransomKit

/// Has macOS draw an SVG, which runs none of its scripts, and loads nothing it names.
///
/// It's drawn apart from the main thread, since a drawing can take any time at all, and one made to do harm never ends.
nonisolated enum SVGDrawing {
    struct Drawn: Sendable {
        let image: CGImage
        /// In points.
        let size: CGSize
    }

    enum Outcome: Sendable {
        case drawn(Drawn)
        /// It can't be read, as when it's half typed.
        case unreadable
        case tooLarge
        case tooSlow
    }

    static let mostBytes = 10_000_000
    private static let mostPixels: CGFloat = 16_000_000
    private static let longestSide: CGFloat = 16000
    private static let queue = DispatchQueue(label: "transom.app.drawing", attributes: .concurrent)

    /// `scale` is how many pixels a point gets, as far as there's room for them.
    @concurrent
    static func draw(
        _ text: DocumentText, scale: CGFloat, within limit: DispatchTimeInterval = .seconds(5)
    ) async -> Outcome {
        guard text.end.bytes <= mostBytes else {
            return .tooLarge
        }
        let data = data(of: text.string)
        // Nothing can stop a drawing halfway, so it's left behind.
        let (outcomes, outcome) = AsyncStream.makeStream(of: Outcome.self, bufferingPolicy: .bufferingOldest(1))
        queue.async {
            outcome.yield(drawn(data, scale))
            outcome.finish()
        }
        queue.asyncAfter(deadline: .now() + limit) { outcome.finish() }
        for await outcome in outcomes {
            return outcome
        }
        return .tooSlow
    }

    /// The text is UTF-8 here, whatever its first line says of the file.
    private static func data(of text: String) -> Data {
        guard text.hasPrefix("<?xml"), let end = text.range(of: "?>") else {
            return Data(text.utf8)
        }
        return Data(text[end.upperBound...].utf8)
    }

    private static func drawn(_ data: Data, _ scale: CGFloat) -> Outcome {
        // Anything else that macOS can draw isn't one.
        guard let image = NSImage(data: data), image.size.width > 0, image.size.height > 0,
              image.size.width.isFinite, image.size.height.isFinite else {
            return .unreadable
        }
        let shrinking = min(1, longestSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * shrinking, height: image.size.height * shrinking)
        let most = min(sqrt(mostPixels / (size.width * size.height)), longestSide / max(size.width, size.height))
        let scale = min(scale, most)
        let width = max(Int((size.width * scale).rounded(.up)), 1)
        let height = max(Int((size.height * scale).rounded(.up)), 1)
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return .tooLarge
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        image.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage().map { .drawn(Drawn(image: $0, size: size)) } ?? .tooLarge
    }
}
#endif
