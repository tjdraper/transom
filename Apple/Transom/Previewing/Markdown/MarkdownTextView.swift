#if os(macOS)
import AppKit

/// The text of a Markdown preview, which can be selected and copied, and not changed.
class MarkdownTextView: NSTextView {
    /// Nil for all the room there is.
    var widestText: CGFloat?
    private static let margin = NSSize(width: 28, height: 22)

    var onFocus: (() -> Void)?
    /// Called for a click that isn't on a link and doesn't select anything, with the character it's on.
    var onClick: ((Int) -> Void)?
    // AppKit never returns when a text view is its own delegate.
    private let links = MarkdownClicks()
    var onTarget: ((MarkdownTarget, Int) -> Void)? {
        get { links.onTarget }
        set { links.onTarget = newValue }
    }

    // The layout manager doesn't keep it.
    private let marks = MarkdownHiding()

    init() {
        let storage = NSTextStorage()
        let manager = MarkdownLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        storage.addLayoutManager(manager)
        manager.addTextContainer(container)
        manager.allowsNonContiguousLayout = false
        super.init(frame: .zero, textContainer: container)
        manager.delegate = marks
        isEditable = false
        isSelectable = true
        isRichText = true
        drawsBackground = true
        isVerticallyResizable = true
        isHorizontallyResizable = false
        minSize = .zero
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textContainerInset = Self.margin
        // The colors of links are in the text, since a summary that opens is one too.
        linkTextAttributes = [.cursor: NSCursor.pointingHand]
        isAutomaticLinkDetectionEnabled = false
        isAutomaticDataDetectionEnabled = false
        displaysLinkToolTips = true
        delegate = links
        setAccessibilityLabel(String(localized: "Preview"))
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    override init(frame: NSRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
    }

    /// `room` is how tall the part of it that shows is. There's empty space below the end, as in the editor.
    func fit(width: CGFloat, room: CGFloat) {
        let margin = max(Self.margin.width, ((width - (widestText ?? width)) / 2).rounded(.down))
        if textContainerInset.width != margin {
            textContainerInset = NSSize(width: margin, height: Self.margin.height)
        }
        self.room = room
        if frame.width != width {
            setFrameSize(NSSize(width: width, height: frame.height))
        }
        settle()
    }

    /// Makes it as tall as its text. AppKit would only find out as the text is scrolled into view, and until then,
    /// nothing could be scrolled to.
    func settle() {
        guard let layoutManager, let textContainer else {
            return
        }
        layoutManager.ensureLayout(for: textContainer)
        scaleTables()
        setFrameSize(frame.size)
    }

    private var room: CGFloat = 0

    override func setFrameSize(_ size: NSSize) {
        // The text view sizes itself to its text, and then this adds the space.
        guard let layoutManager, let textContainer, room > 0 else {
            super.setFrameSize(size)
            return
        }
        let text = layoutManager.usedRect(for: textContainer).height + 2 * textContainerInset.height
        super.setFrameSize(NSSize(width: size.width, height: max(text + room / 2, room)))
    }

    override func becomeFirstResponder() -> Bool {
        onFocus?()
        return super.becomeFirstResponder()
    }

    override func mouseDown(with event: NSEvent) {
        onFocus?()
        links.wasClicked = false
        super.mouseDown(with: event)
        // By now the button is up again.
        guard event.clickCount == 1, !links.wasClicked, selectedRange().length == 0 else {
            return
        }
        onClick?(characterIndexForInsertion(at: convert(event.locationInWindow, from: nil)))
    }

    /// The server that an image is on, for one from the internet.
    var imageHost: ((MarkdownImageAttachment) -> String?)?

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event)
        let place = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
        // The nearest gap between characters can be on either side of an image.
        let near = [place, place - 1].filter { $0 >= 0 && $0 < textStorage?.length ?? 0 }
        let host = near.lazy.compactMap { [self] index -> String? in
            let image = textStorage?.attribute(.attachment, at: index, effectiveRange: nil) as? MarkdownImageAttachment
            return image.flatMap { imageHost?($0) }
        }.first
        if let host, let menu {
            menu.insertItem(ImageDomainMenu.shared.item(for: host), at: 0)
            menu.insertItem(.separator(), at: 1)
        }
        return menu
    }

    // MARK: Copying

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [.string, .rtf]
    }

    override func writeSelection(to pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard type == .string, let textStorage else {
            return super.writeSelection(to: pasteboard, type: type)
        }
        let selected = selectedRanges.map(\.rangeValue).map { textStorage.attributedSubstring(from: $0) }
        return pasteboard.setString(selected.map(Self.plain).joined(separator: "\n"), forType: .string)
    }

    /// Text as other apps can use it, with an image's words in its place.
    static func plain(_ text: NSAttributedString) -> String {
        let result = NSMutableString(string: text.string)
        text.enumerateAttribute(
            .attachment, in: NSRange(location: 0, length: text.length), options: .reverse
        ) { value, range, _ in
            guard let attachment = value as? NSTextAttachment else {
                return
            }
            let words = (attachment as? MarkdownImageAttachment)?.words ?? attachment.image?.accessibilityDescription
            result.replaceCharacters(in: range, with: words ?? "")
        }
        return (result as String).replacingOccurrences(of: "\u{2028}", with: "\n")
            .replacingOccurrences(of: "\u{FE0E}", with: "")
    }
}

extension NSTextStorage {
    /// Puts some text in place of other. Replacing all of a long one, as for another look, takes AppKit many seconds
    /// when it's done in one step.
    func exchange(_ range: NSRange, for text: NSAttributedString) {
        guard NSMaxRange(range) == length else {
            replaceCharacters(in: range, with: text)
            return
        }
        beginEditing()
        deleteCharacters(in: range)
        append(text)
        endEditing()
    }
}

/// What a click on a link does.
private final class MarkdownClicks: NSObject, NSTextViewDelegate {
    var onTarget: ((MarkdownTarget, Int) -> Void)?
    var wasClicked = false

    func textView(_: NSTextView, clickedOnLink link: Any, at index: Int) -> Bool {
        wasClicked = true
        if let target = link as? MarkdownTarget {
            onTarget?(target, index)
        }
        // Nothing else may open it.
        return true
    }
}
#endif
