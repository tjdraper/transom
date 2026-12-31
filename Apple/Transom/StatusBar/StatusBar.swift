#if os(macOS)
import AppKit
import Observation
import TransomCore
import TransomKit

/// The bar below a window's editors, about the one being used. Each item says one thing about the file
/// or the project, and a click changes or opens it.
final class StatusBar: NSView {
    /// In order. The empty ones are filled in by the slices that add what they show: linting and problems
    /// by D5, and indexing by D3.
    private enum Item: Int, CaseIterable {
        case connection, unsaved, trouble
        case linting, indexing, problems
        case newFile, picture, position, language, indentation, encoding, lineEndings, runner

        var isOnLeft: Bool {
            rawValue <= Self.trouble.rawValue
        }
    }

    weak var tab: FileTab? {
        didSet { update() }
    }

    private var file: OpenFile? {
        tab?.file
    }

    private let workspace: Workspace
    private var buttons: [Item: StatusBarButton] = [:]
    private let loading = LoadingProgress()
    private let copying = CopyingProgress()
    private var isUpdateDue = false

    init(workspace: Workspace) {
        self.workspace = workspace
        super.init(frame: .zero)
        var left: [NSView] = []
        var right: [NSView] = []
        for item in Item.allCases {
            let button = StatusBarButton { [weak self] button in
                self?.open(item, from: button)
            }
            buttons[item] = button
            if item.isOnLeft {
                left.append(button)
            } else {
                right.append(button)
            }
        }
        loading.onStop = { [weak self] in
            self?.file?.stopOpening()
        }
        copying.onStop = { [workspace] in
            workspace.copies.stop()
        }
        left += [loading, copying]
        let stack = NSStackView()
        stack.setViews(left, in: .leading)
        stack.setViews(right, in: .trailing)
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        let line = NSBox()
        line.boxType = .separator
        for view in [stack, line] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 26),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.topAnchor.constraint(equalTo: topAnchor),
        ])
        setAccessibilityRole(.group)
        setAccessibilityLabel(String(localized: "Status bar"))
        update()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    /// Shows how things are, once for however many times it's asked before the next frame, so typing never
    /// waits for it.
    func update() {
        guard !isUpdateDue else {
            return
        }
        isUpdateDue = true
        Task { [weak self] in
            self?.isUpdateDue = false
            self?.updateNow()
        }
    }

    private func updateNow() {
        withObservationTracking {
            showProject()
            showFile()
        } onChange: { [weak self] in
            Task { @MainActor in self?.update() }
        }
    }

    // MARK: What each item says

    private func showProject() {
        let runner = workspace.runner
        let connection: String? = switch runner.state {
        case .connected: nil
        case .connecting: String(localized: "Connecting to \(runner.name)…")
        case .offline where runner.isThisMac: String(localized: "This Mac’s runner is off")
        case .offline: String(localized: "\(runner.name) can’t be reached")
        case .refused: String(localized: "\(runner.name) needs attention")
        }
        set(.connection, connection, symbol: "bolt.horizontal.circle")
        set(.runner, runner.isThisMac ? nil : runner.name, symbol: "desktopcomputer")

        copying.show(workspace.copies.progress)
        let count = unsaved.count
        set(.unsaved, count == 0 ? nil : String(localized: "\(count) unsaved"), symbol: StatusBarButton.unsavedSymbol)
    }

    private var unsaved: [String] {
        workspace.unsavedPaths.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private func showFile() {
        set(.trouble, trouble, symbol: "exclamationmark.triangle")
        set(.newFile, file?.isReady == true && file?.isNewToGit == true ? String(localized: "New file") : nil)
        set(.picture, picture)
        loading.show(file)
        guard let file, file.isReady, let textView = tab?.editor?.canvas.textView else {
            for item in [Item.position, .language, .indentation, .encoding, .lineEndings] {
                set(item, nil)
            }
            return
        }
        let document = file.document
        let place = document.place(of: textView.primarySelection().head)
        let cursors = textView.selectionCount()
        let position = "\(place.line + 1):\(place.column + 1)"
        set(.position, cursors > 1 ? String(localized: "\(cursors) cursors") : position)
        buttons[.position]?.setAccessibilityLabel(
            String(localized: "Line \(place.line + 1), column \(place.column + 1)")
        )
        set(.language, document.language().title)
        let indentation = document.indentation()
        set(.indentation, indentation.usesTabs
            ? String(localized: "Tabs") : String(localized: "\(indentation.columns) Spaces"))
        let encoding = file.status.state.encoding
        set(.encoding, EncodingName(rawValue: encoding)?.title ?? encoding)
        set(.lineEndings, LineEndingName(document.lineEnding()).title)
    }

    /// An image's size in pixels and bytes, or a PDF's page, and how far it's zoomed.
    private var picture: String? {
        guard let view = tab?.zoomable else {
            return nil
        }
        let zoomed = "\(view.percent)%"
        if let pdf = view as? PDFTabView {
            return [pdf.place, LargeFiles.text(for: pdf.bytes), zoomed].compactMap(\.self).joined(separator: ", ")
        }
        let shown: Picture.Shown? = if case let .shown(shown) = file?.picture?.state { shown } else { nil }
        let size = (shown?.size ?? tab?.preview?.size).map { size in
            "\(Int(size.width.rounded())) × \(Int(size.height.rounded()))"
        }
        return [size, shown?.bytes.map(LargeFiles.text(for:)), zoomed].compactMap(\.self).joined(separator: ", ")
    }

    private var trouble: String? {
        if !workspace.runner.isKeepingEdits {
            return String(localized: "Some edits can’t be kept on this Mac")
        }
        guard let file else {
            return nil
        }
        if file.hasText, let refusal = file.status.refusal {
            return FailureText.text(for: refusal)
        }
        if !file.status.state.conflicts.isEmpty {
            return String(localized: "Changed in two places")
        }
        if file.status.state.file == "missing" {
            return String(localized: "Deleted")
        }
        return file.isReady && !file.status.state.writable ? String(localized: "Read-only") : nil
    }

    private func set(_ item: Item, _ text: String?, symbol: String? = nil) {
        buttons[item]?.show(text, symbol: symbol)
    }

    // MARK: Clicks

    private func open(_ item: Item, from button: NSButton) {
        switch item {
        case .connection, .runner: NSApp.sendAction(#selector(AppDelegate.showRunners(_:)), to: nil, from: self)
        case .position: NSApp.sendAction(#selector(EditorWindowController.goToLine(_:)), to: nil, from: self)
        case .unsaved: pop(unsavedMenu(), from: button)
        case .indentation: pop(MainMenu.menu(of: .indentation), from: button)
        case .lineEndings: pop(MainMenu.menu(of: .lineEndings), from: button)
        case .encoding: pop(encodingMenu(), from: button)
        case .picture: pop(MainMenu.menu(of: .picture), from: button)
        case .language: pop(MainMenu.menu(of: .language), from: button)
        case .trouble: openTrouble()
        case .linting, .indexing, .problems, .newFile: break
        }
    }

    private func openTrouble() {
        if file?.settling != nil, tab?.comparison == nil {
            NSApp.sendAction(#selector(EditorWindowController.compareVersions(_:)), to: nil, from: self)
        }
    }

    private func pop(_ menu: NSMenu, from button: NSButton) {
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 4), in: button)
    }

    private func unsavedMenu() -> NSMenu {
        let menu = NSMenu()
        let conflicted = Set(workspace.conflictedPaths)
        for path in unsaved {
            let title = workspace.shownPath(of: path)
            let item = NSMenuItem(title: title, action: #selector(openUnsaved(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = path
            if conflicted.contains(path) {
                item.image = NSImage(
                    systemSymbolName: "exclamationmark.triangle",
                    accessibilityDescription: String(localized: "Changed in two places")
                )
                if #available(macOS 27, *) {
                    item.preferredImageVisibility = .visible
                }
            }
            menu.addItem(item)
        }
        if let save = Command.withID("saveAll") {
            menu.addItem(.separator())
            menu.addItem(save.menuItem())
        }
        return menu
    }

    private func encodingMenu() -> NSMenu {
        let menu = NSMenu()
        for submenu in [Command.Submenu.encoding, .rereadAs] {
            let choices = MainMenu.menu(of: submenu)
            let item = NSMenuItem(title: choices.title, action: nil, keyEquivalent: "")
            item.submenu = choices
            menu.addItem(item)
        }
        return menu
    }

    @objc private func openUnsaved(_ sender: NSMenuItem) {
        if let path = sender.representedObject as? String {
            (window?.windowController as? EditorWindowController)?.area.open(path)
        }
    }
}

/// One item of the status bar, which takes no room when it has nothing to say.
private final class StatusBarButton: NSButton {
    static let unsavedSymbol = "circle.fill"

    private let onClick: (NSButton) -> Void
    private var shown: String?

    init(onClick: @escaping (NSButton) -> Void) {
        self.onClick = onClick
        super.init(frame: .zero)
        isBordered = false
        font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        contentTintColor = .secondaryLabelColor
        imagePosition = .imageLeading
        symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 9, weight: .regular)
        lineBreakMode = .byTruncatingTail
        refusesFirstResponder = true
        isHidden = true
        target = self
        action = #selector(clicked)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    func show(_ text: String?, symbol: String?) {
        guard shown != text else {
            return
        }
        shown = text
        isHidden = text == nil
        title = text ?? ""
        setAccessibilityLabel(text)
        image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        if symbol == Self.unsavedSymbol {
            // The same as the dot in an unsaved file's tab.
            image = image?.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [.systemOrange]))
        }
    }

    @objc private func clicked() {
        onClick(self)
    }
}
#endif
