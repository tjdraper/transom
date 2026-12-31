#if os(macOS)
import AppKit
import TransomKit

/// One tab: a file's name, whether it's pinned or unsaved, its shortcut, and a button that closes it.
final class FileTabView: NSView {
    private static let sideRoom: CGFloat = 28

    let tab: FileTab
    private weak var bar: FileTabBar?
    private let label = NSTextField(labelWithString: "")
    private let endMarks = FileTabEndMarks()
    private let closeButton = NSButton()
    private let dot = FileTabView.mark("circle.fill", size: 9, color: .systemOrange)
    private let conflict = FileTabView.mark("exclamationmark.triangle.fill", size: 10, color: .systemOrange)
    private var isFront = false
    private var isInUse = true
    private var name = ""
    private(set) var isHovered = false
    private var pressedAt: NSPoint?

    init(tab: FileTab, bar: FileTabBar) {
        self.tab = tab
        self.bar = bar
        super.init(frame: .zero)
        wantsLayer = true
        label.lineBreakMode = .byTruncatingMiddle
        label.alignment = .center
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        closeButton.isBordered = false
        closeButton.refusesFirstResponder = true
        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        for view in [label, closeButton, endMarks, dot, conflict] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        // Weaker than the name's own width, so it moves over for the shortcut before it's cut short.
        let isCentered = label.centerXAnchor.constraint(equalTo: centerXAnchor)
        isCentered.priority = .defaultLow - 1
        NSLayoutConstraint.activate([
            isCentered,
            closeButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            closeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 16),
            closeButton.heightAnchor.constraint(equalToConstant: 16),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: Self.sideRoom),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -Self.sideRoom),
            label.trailingAnchor.constraint(lessThanOrEqualTo: endMarks.leadingAnchor, constant: -FileTabEndMarks.gap),
            dot.centerXAnchor.constraint(equalTo: closeButton.centerXAnchor),
            dot.centerYAnchor.constraint(equalTo: centerYAnchor),
            conflict.centerXAnchor.constraint(equalTo: closeButton.centerXAnchor),
            conflict.centerYAnchor.constraint(equalTo: centerYAnchor),
            endMarks.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -FileTabEndMarks.margin),
            endMarks.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        setAccessibilitySubrole(.tabButtonSubrole)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    func show(_ name: String, isFront: Bool, isInUse: Bool, shortcut: String?) {
        self.name = name
        let path = tab.path.relative(to: tab.project.project.path)
        toolTip = tab.isDeleted ? String(localized: "\(path) was deleted") : path
        self.isFront = isFront
        self.isInUse = isInUse
        endMarks.show(isPinned: tab.isPinned, shortcut: shortcut)
        showState()
        describe(name)
    }

    // MARK: How it looks

    override var wantsUpdateLayer: Bool {
        true
    }

    override func updateLayer() {
        layer?.cornerRadius = bounds.height / 2
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = isFront ? frontColor : (isHovered ? NSColor.quaternarySystemFill : .clear).cgColor
        layer?.borderColor = NSColor.quaternaryLabelColor.cgColor
        layer?.borderWidth = isFront ? 1 / (window?.backingScaleFactor ?? 2) : 0
    }

    /// The editor's own background where that's lighter than the bar, as the tab in front has to be.
    private var frontColor: CGColor {
        effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor.systemFill.cgColor : EditorTheme.current(for: self).background
    }

    private func showState() {
        showName()
        closeButton.isHidden = !isHovered
        dot.isHidden = isHovered || !tab.isUnsaved || tab.hasConflict
        conflict.isHidden = isHovered || !tab.hasConflict
        showCloseButton()
        needsDisplay = true
    }

    /// The dot grows into it, as in a window's own close button, so it still says the file is unsaved.
    private func showCloseButton() {
        let isUnsaved = tab.isUnsaved
        let symbol = isUnsaved ? "xmark.circle.fill" : "xmark"
        closeButton.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        closeButton.symbolConfiguration = isUnsaved
            ? NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.white, .systemOrange]))
            : NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold)
        closeButton.contentTintColor = isUnsaved ? nil : .secondaryLabelColor
        closeButton.toolTip = isUnsaved
            ? String(localized: "Close this tab. Its changes aren’t saved, and are kept for when you open it again.")
            : String(localized: "Close this tab")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        let options: NSTrackingArea.Options = [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect]
        addTrackingArea(NSTrackingArea(rect: .zero, options: options, owner: self))
        // A tab can move away from the pointer without the pointer moving, such as when one before it closes.
        let pointer = window.map { convert($0.mouseLocationOutsideOfEventStream, from: nil) }
        setHovered(pointer.map { bounds.contains($0) && visibleRect.contains($0) } ?? false)
    }

    override func mouseEntered(with _: NSEvent) {
        setHovered(true)
    }

    override func mouseExited(with _: NSEvent) {
        setHovered(false)
    }

    private func setHovered(_ isHovered: Bool) {
        if self.isHovered != isHovered {
            self.isHovered = isHovered
            showState()
            bar?.showLines()
        }
    }

    // MARK: The mouse

    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        pressedAt = event.locationInWindow
        choose()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = pressedAt else {
            return
        }
        let farEnough: CGFloat = 5
        let distance = hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y)
        if distance > farEnough {
            pressedAt = nil
            beginDragging(with: event)
        }
    }

    override func mouseUp(with _: NSEvent) {
        pressedAt = nil
    }

    override func otherMouseUp(with event: NSEvent) {
        let middleButton = 2
        if event.buttonNumber == middleButton {
            closeClicked()
        } else {
            super.otherMouseUp(with: event)
        }
    }

    private func choose() {
        tab.part?.show(tab)
        tab.part?.focus()
    }

    @objc private func closeClicked() {
        tab.part?.area?.close(tab)
    }

    override func menu(for _: NSEvent) -> NSMenu? {
        FileTabMenu.make(for: tab)
    }

    private func beginDragging(with event: NSEvent) {
        let item = NSPasteboardItem()
        item.setString(tab.path, forType: .transomFileTab)
        let dragged = NSDraggingItem(pasteboardWriter: item)
        dragged.setDraggingFrame(bounds, contents: picture)
        let session = beginDraggingSession(with: [dragged], event: event, source: self)
        // It becomes a window where it's let go, so it shouldn't fly back first.
        session.animatesToStartingPositionsOnCancelOrFail = false
        bar?.beganDragging(self)
    }

    func dragged(to point: NSPoint) {
        bar?.draggedAway(to: point)
    }

    func endedDragging() {
        bar?.endedDragging(self)
    }

    private var picture: NSImage {
        let image = NSImage(size: bounds.size)
        if let picture = bitmapImageRepForCachingDisplay(in: bounds) {
            cacheDisplay(in: bounds, to: picture)
            image.addRepresentation(picture)
        }
        return image
    }

    // MARK: The keyboard

    // As the system's controls do, it takes the keyboard only when Keyboard Navigation is on.
    override var acceptsFirstResponder: Bool {
        NSApp.isFullKeyboardAccessEnabled && window?.currentEvent?.type != .leftMouseDown
    }

    override var canBecomeKeyView: Bool {
        super.canBecomeKeyView && NSApp.isFullKeyboardAccessEnabled
    }

    override var focusRingMaskBounds: NSRect {
        bounds
    }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
    }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .leftArrow: bar?.focusNeighbor(of: self, -1)
        case .rightArrow: bar?.focusNeighbor(of: self, 1)
        case .downArrow: showMenu()
        case .carriageReturn, .enter: choose()
        case .delete, .deleteForward: closeClicked()
        default:
            if event.charactersIgnoringModifiers == " " {
                choose()
            } else {
                super.keyDown(with: event)
            }
        }
    }

    @discardableResult
    private func showMenu() -> Bool {
        FileTabMenu.make(for: tab)?.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: self) ?? false
    }

    // MARK: VoiceOver

    private func describe(_ name: String) {
        var label = name
        if let shortcut = endMarks.shortcut {
            label += ", " + shortcut
        }
        if tab.isPinned {
            label += ", " + String(localized: "pinned")
        }
        if tab.isUnsaved {
            label += ", " + String(localized: "unsaved")
        }
        if tab.hasConflict {
            label += ", " + String(localized: "changed in two places")
        }
        if tab.isDeleted {
            label += ", " + String(localized: "deleted")
        }
        setAccessibilityLabel(label)
        setAccessibilityValue(isFront ? 1 : 0)
        setAccessibilityCustomActions([
            NSAccessibilityCustomAction(name: String(localized: "Close")) { [weak self] in
                self?.closeClicked()
                return true
            },
        ])
    }

    override func accessibilityPerformPress() -> Bool {
        choose()
        return true
    }

    override func accessibilityPerformShowMenu() -> Bool {
        showMenu()
    }
}

extension FileTabView {
    fileprivate static func mark(_ symbol: String, size: CGFloat, color: NSColor) -> NSImageView {
        let view = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        view.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: size, weight: .regular)
        view.contentTintColor = color
        return view
    }

    /// With a line through it once the file is gone.
    fileprivate func showName() {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingMiddle
        label.attributedStringValue = NSAttributedString(string: name, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: isFront ? .medium : .regular),
            .foregroundColor: isFront && isInUse ? NSColor.labelColor : .secondaryLabelColor,
            .strikethroughStyle: tab.isDeleted ? NSUnderlineStyle.single.rawValue : 0,
            .paragraphStyle: style,
        ])
    }
}
#endif
