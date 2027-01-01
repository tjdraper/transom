#if os(macOS)
import AppKit
import TransomKit

/// The thin bar above an editor with its file's path. Each part opens a list of what's beside it.
final class BreadcrumbBar: NSView {
    static let height: CGFloat = 26
    private static let spacing: CGFloat = 14
    private static let margin: CGFloat = 10

    weak var part: EditorPart?
    private var shown: [Breadcrumb] = []
    private var buttons: [BreadcrumbButton] = []
    private var separators: [NSImageView] = []
    private lazy var overflow = BreadcrumbButton.forHiddenFolders(bar: self)
    private var hiddenCount = 0
    /// Kept while their menus are open, since a menu doesn't keep what fills it.
    private var lists: [BreadcrumbMenu] = []
    private let previewSwitch = PreviewSwitch()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        clipsToBounds = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(String(localized: "Breadcrumbs"))
        previewSwitch.isHidden = true
        previewSwitch.target = self
        previewSwitch.action = #selector(switchPreview)
        addSubview(previewSwitch)
        overflow.isHidden = true
        addSubview(overflow)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    override var isFlipped: Bool {
        true
    }

    override var wantsUpdateLayer: Bool {
        true
    }

    override func updateLayer() {
        // One surface with the text below it.
        layer?.backgroundColor = EditorTheme.current(for: self).background
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        layOutParts()
    }

    // MARK: What it shows

    /// Shows the path of the tab in front.
    func update() {
        guard let part, let tab = part.front else {
            return
        }
        let wasHidden = previewSwitch.isHidden, count = previewSwitch.segmentCount
        previewSwitch.show(tab)
        if previewSwitch.isHidden != wasHidden || previewSwitch.segmentCount != count {
            layOutParts()
        }
        let project = part.workspace.openProject?.project
        let parts = tab.isScratch
            ? [Breadcrumb(name: tab.path.lastPathComponent, path: tab.path)]
            : Breadcrumb.parts(of: tab.path, inProject: project?.name ?? "/", at: project?.path ?? "/")
        guard parts != shown else {
            return
        }
        shown = parts
        (buttons + separators).forEach { $0.removeFromSuperview() }
        buttons = parts.enumerated().map { index, crumb in
            BreadcrumbButton(crumb, isFile: index == parts.count - 1, bar: self)
        }
        separators = parts.dropFirst().map { _ in
            let image = NSImage(systemSymbolName: "chevron.compact.right", accessibilityDescription: nil) ?? NSImage()
            let separator = NSImageView(image: image)
            separator.contentTintColor = .tertiaryLabelColor
            separator.cell?.setAccessibilityElement(false)
            return separator
        }
        (buttons + separators).forEach(addSubview)
        layOutParts()
    }

    @objc private func switchPreview() {
        part?.becomeActive()
        if let command = previewSwitch.command {
            NSApp.sendAction(command.action, to: nil, from: command.menuItem())
        }
    }

    private func layOutParts() {
        let switchSize = previewSwitch.fittingSize
        previewSwitch.frame = NSRect(
            x: bounds.width - Self.margin - switchSize.width, y: ((bounds.height - switchSize.height) / 2).rounded(),
            width: switchSize.width, height: switchSize.height
        )
        let room = bounds.width - (previewSwitch.isHidden ? 0 : switchSize.width + Self.margin) - 2 * Self.margin
        let widths = buttons.map { ceil($0.intrinsicContentSize.width) }
        let menuWidth = ceil(overflow.intrinsicContentSize.width)
        hiddenCount = Breadcrumb.hiddenCount(widths, in: room, spacing: Self.spacing, menuWidth: menuWidth)
        overflow.isHidden = hiddenCount == 0
        overflow.toolTip = hiddenCount == 0 ? nil : shown[hiddenCount - 1].path
        var x = Self.margin
        if hiddenCount > 0 {
            overflow.frame = NSRect(x: x, y: 2, width: menuWidth, height: bounds.height - 4)
            x += menuWidth + Self.spacing
        }
        let focused = window?.firstResponder
        for (index, button) in buttons.enumerated() {
            let isHidden = index < hiddenCount
            if isHidden, button === focused {
                window?.makeFirstResponder(overflow)
            }
            button.isHidden = isHidden
            if index > 0 {
                separators[index - 1].isHidden = isHidden
            }
            guard !isHidden else {
                continue
            }
            if index > 0 {
                separators[index - 1].frame = NSRect(
                    x: x - Self.spacing, y: 0, width: Self.spacing, height: bounds.height
                )
            }
            // Only the last part can be wider than what's left, when even it alone doesn't fit.
            let width = min(widths[index], max(Self.margin + room - x, 0))
            button.frame = NSRect(x: x, y: 2, width: width, height: bounds.height - 4)
            x += width + Self.spacing
        }
        if hiddenCount == 0, overflow === focused {
            window?.makeFirstResponder(buttons.first)
        }
    }

    // MARK: The keyboard

    /// Puts the keyboard on the file, from where the arrows go to the folders.
    func focus() {
        window?.makeFirstResponder(buttons.last)
    }

    func focusNeighbor(of button: BreadcrumbButton, _ step: Int) {
        let visible = (hiddenCount > 0 ? [overflow] : []) + buttons.dropFirst(hiddenCount)
        if let index = visible.firstIndex(of: button), visible.indices.contains(index + step) {
            window?.makeFirstResponder(visible[index + step])
        }
    }

    func leave() {
        part?.focus()
    }

    // MARK: Lists

    func open(_ button: BreadcrumbButton) {
        // Nothing is beside a scratch file.
        guard part?.front?.isScratch == false else {
            return
        }
        if button === overflow {
            openHidden()
        } else if let index = buttons.firstIndex(of: button) {
            // Nothing is beside the project's own folder, so it lists what's in it.
            guard let list = list(of: shown[max(index - 1, 0)].path) else {
                return
            }
            lists = [list]
            pop(up: list.menu, from: button)
        }
    }

    /// Lists the folders there's no room for, from the nearest one up as in a window's title. Each opens onto
    /// what's in it.
    private func openHidden() {
        let menu = NSMenu(title: String(localized: "Folders That Don’t Fit"))
        lists = []
        for crumb in shown.prefix(hiddenCount).reversed() {
            guard let list = list(of: crumb.path) else {
                return
            }
            lists.append(list)
            let item = menu.addItem(withTitle: crumb.name, action: nil, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
            item.submenu = list.menu
        }
        pop(up: menu, from: overflow)
    }

    private func list(of folder: String) -> BreadcrumbMenu? {
        guard let part else {
            return nil
        }
        return BreadcrumbMenu(of: folder, in: part.workspace, onPath: Set(shown.map(\.path))) { [weak part] path in
            part?.open(path)
        }
    }

    private func pop(up menu: NSMenu, from button: BreadcrumbButton) {
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 4), in: button)
    }
}

/// A folder of the path, the file, or the menu of the folders there's no room for.
final class BreadcrumbButton: NSButton {
    private weak var bar: BreadcrumbBar?

    private init(title: String, help: String, bar: BreadcrumbBar) {
        self.bar = bar
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        contentTintColor = .secondaryLabelColor
        lineBreakMode = .byTruncatingMiddle
        target = self
        action = #selector(clicked)
        // A button's cell is what VoiceOver meets, and setting these on the button makes it a second one.
        cell?.setAccessibilityRole(.popUpButton)
        cell?.setAccessibilityHelp(help)
    }

    convenience init(_ crumb: Breadcrumb, isFile: Bool, bar: BreadcrumbBar) {
        self.init(title: crumb.name, help: String(localized: "Lists what’s beside it"), bar: bar)
        toolTip = crumb.path
        if isFile {
            contentTintColor = .labelColor
        }
    }

    static func forHiddenFolders(bar: BreadcrumbBar) -> BreadcrumbButton {
        let button = BreadcrumbButton(
            title: "", help: String(localized: "Lists the folders that don’t fit"), bar: bar
        )
        button.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: nil)
        button.imagePosition = .imageOnly
        button.cell?.setAccessibilityLabel(String(localized: "More Folders"))
        return button
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    /// Also when macOS's own setting keeps the keyboard to text and lists, since a command leads here.
    override var acceptsFirstResponder: Bool {
        true
    }

    @objc private func clicked() {
        bar?.open(self)
    }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .leftArrow: bar?.focusNeighbor(of: self, -1)
        case .rightArrow: bar?.focusNeighbor(of: self, 1)
        case .downArrow, .carriageReturn, .enter: bar?.open(self)
        default: super.keyDown(with: event)
        }
    }

    override func cancelOperation(_: Any?) {
        bar?.leave()
    }

    override func accessibilityPerformShowMenu() -> Bool {
        bar?.open(self)
        return true
    }
}
#endif
