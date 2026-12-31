#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// An image in a Markdown preview, or a box with what it shows until there is one.
nonisolated final class MarkdownImageAttachment: NSTextAttachment {
    enum State {
        case waiting
        /// It's on the internet, on a server with this name, and nobody has asked for it.
        case notAsked(String)
        case loading
        case shown(NSImage, NSSize)
        case failed(String)
    }

    private static let boxHeight: CGFloat = 26
    private static let boxPadding: CGFloat = 9

    let address: String
    let darkAddress: String
    let title: String
    /// What it shows, in words.
    let words: String
    private let width: transom.PreviewLength
    private let height: transom.PreviewLength
    private let look: MarkdownLook
    private(set) var state = State.waiting

    init(_ image: transom.PreviewImage, look: MarkdownLook) {
        address = String(image.address)
        darkAddress = String(image.darkAddress)
        title = String(image.title)
        words = String(image.description)
        width = image.width
        height = image.height
        self.look = look
        super.init(data: nil, ofType: nil)
        show(.waiting)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not kept in a file")
    }

    @MainActor
    func change(to state: State) {
        show(state)
    }

    private func show(_ state: State) {
        self.state = state
        if case let .shown(image, _) = state {
            self.image = image
            image.accessibilityDescription = words
        } else {
            image = box()
        }
    }

    // MARK: How large it is

    override func attachmentBounds(
        for container: NSTextContainer?, proposedLineFragment line: CGRect, glyphPosition _: CGPoint,
        characterIndex _: Int
    ) -> CGRect {
        guard let size = image?.size, size.width > 0, size.height > 0 else {
            return .zero
        }
        let room = max(line.width - 2 * (container?.lineFragmentPadding ?? 0), 20)
        guard case let .shown(_, own) = state else {
            // Beside the text, as a word would be.
            return CGRect(origin: CGPoint(x: 0, y: -8), size: CGSize(width: min(size.width, room), height: size.height))
        }
        return CGRect(origin: .zero, size: Self.fitted(own, width: width, height: height, in: room))
    }

    /// How wide it would be with any amount of room.
    var naturalWidth: CGFloat {
        guard case let .shown(_, own) = state else {
            return image?.size.width ?? 0
        }
        return width.isPercent ? 0 : Self.fitted(own, width: width, height: height, in: .greatestFiniteMagnitude).width
    }

    /// The size a browser gives it, and never wider than there's room for.
    static func fitted(
        _ own: NSSize, width: transom.PreviewLength, height: transom.PreviewLength, in room: CGFloat
    ) -> CGSize {
        let ratio = own.height / own.width
        var size = own
        // How much room a share of the height is of isn't known, so that counts as none.
        let asked = height.isPercent ? 0 : height.value
        if width.value > 0 {
            size.width = width.isPercent ? room * width.value / 100 : width.value
            size.height = asked > 0 ? asked : size.width * ratio
        } else if asked > 0 {
            size = NSSize(width: asked / ratio, height: asked)
        }
        let shrinking = min(1, room / max(size.width, 1))
        return CGSize(width: max(size.width * shrinking, 1), height: max(size.height * shrinking, 1))
    }

    // MARK: Without an image

    private var label: String {
        let words = words.isEmpty ? address.lastPathComponent : words
        return switch state {
        case let .notAsked(host): String(localized: "\(words) (click to load from \(host))")
        case .loading: String(localized: "\(words) (loading…)")
        case let .failed(why): String(localized: "\(words) (\(why))")
        case .waiting, .shown: words
        }
    }

    private func box() -> NSImage {
        let color = if case .notAsked = state { look.link } else { look.secondary }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let text = NSAttributedString(string: label, attributes: [
            .font: NSFont.systemFont(ofSize: 12), .foregroundColor: color, .paragraphStyle: style,
        ])
        let longest: CGFloat = 420
        let size = NSSize(
            width: min(ceil(text.size().width), longest) + 2 * Self.boxPadding, height: Self.boxHeight
        )
        let border = look.border
        let image = NSImage(size: size, flipped: true) { rect in
            let path = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
            border.setStroke()
            path.stroke()
            text.draw(in: rect.insetBy(dx: Self.boxPadding, dy: 5))
            return true
        }
        image.accessibilityDescription = label
        return image
    }
}
#endif
