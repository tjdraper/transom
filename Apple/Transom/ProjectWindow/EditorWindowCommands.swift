#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore
import TransomKit

/// What the commands about a window's files do.
extension EditorWindowController: NSMenuItemValidation {
    private static let needingAReadyFile: Set<Selector> = [
        #selector(goToLine(_:)), #selector(setIndentation(_:)), #selector(convertLineEndings(_:)),
        #selector(setEncoding(_:)), #selector(readAgain(_:)), #selector(save(_:)), #selector(setLanguage(_:)),
    ]

    private static let needingATab: Set<Selector> = [
        #selector(moveTabToFileWindow(_:)), #selector(copyPath(_:)), #selector(copyRelativePath(_:)),
    ]

    /// The tab a command is about: the one whose own menu it's in, or the one in front.
    private func tab(for sender: Any?) -> FileTab? {
        ((sender as? NSMenuItem)?.menu as? FileTabMenu)?.tab ?? area.front
    }

    private var file: OpenFile? {
        area.front?.file
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let action = item.action else {
            return true
        }
        item.state = isChosen(action, item.representedObject as? String) ? .on : .off
        let tab = tab(for: item)
        if Self.needingAReadyFile.contains(action) {
            return file?.isReady == true
        }
        if Self.needingATab.contains(action) {
            return tab != nil
        }
        switch action {
        case #selector(saveAll(_:)):
            return project.hasUnsaved
        case #selector(closeTab(_:)):
            item.title = tab == nil ? String(localized: "Close Project") : String(localized: "Close File Tab")
            return true
        case #selector(revealOpenFile(_:)):
            return tab?.path.isInside(project.project.path) == true
        case #selector(showProjectWindow(_:)):
            return self is FileWindowController
        default:
            return canArrange(action, tab, item)
        }
    }

    private func canArrange(_ action: Selector, _ tab: FileTab?, _ item: NSMenuItem) -> Bool {
        switch action {
        case #selector(splitRight(_:)):
            return tab?.part?.hasRoomToSplit(to: .right) == true
        case #selector(splitDown(_:)):
            return tab?.part?.hasRoomToSplit(to: .bottom) == true
        case #selector(showNextEditor(_:)), #selector(showPreviousEditor(_:)):
            return area.parts.count > 1
        default:
            return canChangeTabs(action, tab, item)
        }
    }

    private func canChangeTabs(_ action: Selector, _ tab: FileTab?, _ item: NSMenuItem) -> Bool {
        let tabs = tab?.part?.tabs ?? []
        switch action {
        case #selector(closeOtherTabs(_:)):
            return tabs.contains { $0 !== tab && !$0.isPinned }
        case #selector(closeTabsToRight(_:)):
            return !tabsToRight(of: tab).isEmpty
        case #selector(reopenClosedTab(_:)):
            return ProjectWindows.shared.canReopenTab(in: project)
        case #selector(togglePin(_:)):
            item.title = tab?.isPinned == true
                ? String(localized: "Unpin File Tab") : String(localized: "Pin File Tab")
            return tab != nil
        case #selector(showNextTab(_:)), #selector(showPreviousTab(_:)):
            return area.active.tabs.count > 1
        case #selector(showTabByNumber(_:)):
            return tabNumbered(item.representedObject as? String) != nil
        default:
            return true
        }
    }

    private func isChosen(_ action: Selector, _ value: String?) -> Bool {
        guard let file, file.isReady, let value else {
            return false
        }
        switch action {
        case #selector(setLanguage(_:)):
            return value == String(file.document.language().id())
        case #selector(setIndentation(_:)):
            let indentation = file.document.indentation()
            return value == (indentation.usesTabs ? "tabs" : "\(indentation.columns)")
        case #selector(convertLineEndings(_:)):
            return value == LineEndingName(file.document.lineEnding()).rawValue
        case #selector(setEncoding(_:)):
            return value == file.status.state.encoding
        default:
            return false
        }
    }

    // MARK: Saving

    /// Saves the file being edited, and no other.
    @objc func save(_: Any?) {
        guard let file, canSave() else {
            return
        }
        Task.immediate { [client = project.runner.client] in
            await client.save([file.prepareToSave()].compactMap(\.self))
        }
    }

    /// Saves every file of the project with unsaved changes, open or not (§5 of the plan).
    @objc func saveAll(_: Any?) {
        guard canSave() else {
            return
        }
        let files = project.openFiles
        for file in files {
            file.commitComposing()
        }
        Task.immediate { [client = project.runner.client, id = project.project.id] in
            var prepared: [DocumentToSave] = []
            for file in files where file.isUnsaved {
                await file.prepareToSave().map { prepared.append($0) }
            }
            await client.save(prepared)
            do {
                let refused = try await client.saveOthers(inProject: id, except: files.compactMap(\.link))
                if let first = refused.first {
                    let title = String(localized: "“\(first.path.lastPathComponent)” couldn’t be saved")
                    FailureAlert.show(title, first.error, over: window)
                }
            } catch {
                FailureAlert.show(String(localized: "Not everything could be saved"), error, over: window)
            }
        }
    }

    private func canSave() -> Bool {
        guard !project.runner.isConnected else {
            return true
        }
        FailureAlert.show(
            String(localized: "Nothing can be saved right now"),
            String(localized: """
            \(project.runner.name) can’t be reached. Your changes are kept on this Mac until it’s back.
            """),
            over: window
        )
        return false
    }

    // MARK: Closing tabs

    /// Without a file open, there's only the window itself to close.
    @objc func closeTab(_ sender: Any?) {
        if let tab = tab(for: sender) {
            area.close(tab)
        } else {
            window?.performClose(nil)
        }
    }

    /// Leaves pinned tabs open.
    @objc func closeOtherTabs(_ sender: Any?) {
        guard let tab = tab(for: sender), let part = tab.part else {
            return
        }
        part.show(tab)
        for other in part.tabs where other !== tab && !other.isPinned {
            area.close(other)
        }
    }

    @objc func closeTabsToRight(_ sender: Any?) {
        for other in tabsToRight(of: tab(for: sender)) {
            area.close(other)
        }
    }

    private func tabsToRight(of tab: FileTab?) -> [FileTab] {
        guard let tab, let part = tab.part, let index = part.index(of: tab) else {
            return []
        }
        return part.tabs.suffix(from: index + 1).filter { !$0.isPinned }
    }

    @objc func reopenClosedTab(_: Any?) {
        ProjectWindows.shared.reopenTab(in: area)
    }

    /// Closes the project's window, and its file windows with it.
    @objc func closeProject(_: Any?) {
        ProjectWindows.shared.window(of: project)?.window?.performClose(nil)
    }

    // MARK: Arranging tabs

    @objc func togglePin(_ sender: Any?) {
        if let tab = tab(for: sender) {
            tab.part?.setPinned(!tab.isPinned, tab)
        }
    }

    @objc func splitRight(_ sender: Any?) {
        if let tab = tab(for: sender) {
            area.splitCopying(tab, to: .right)
        }
    }

    @objc func splitDown(_ sender: Any?) {
        if let tab = tab(for: sender) {
            area.splitCopying(tab, to: .bottom)
        }
    }

    @objc func moveTabToFileWindow(_ sender: Any?) {
        if let tab = tab(for: sender) {
            ProjectWindows.shared.moveToNewWindow(tab)
        }
    }

    // MARK: Going between tabs

    @objc func showNextTab(_: Any?) {
        showNeighbor(1)
    }

    @objc func showPreviousTab(_: Any?) {
        showNeighbor(-1)
    }

    /// Starts over at the end.
    private func showNeighbor(_ step: Int) {
        let part = area.active
        guard let index = part.front.flatMap(part.index(of:)) else {
            return
        }
        part.show(part.tabs[(index + step + part.tabs.count) % part.tabs.count])
        part.focus()
    }

    @objc func showTabByNumber(_ sender: NSMenuItem) {
        if let tab = tabNumbered(sender.representedObject as? String) {
            area.active.show(tab)
            area.active.focus()
        }
    }

    private func tabNumbered(_ value: String?) -> FileTab? {
        let tabs = area.active.tabs
        guard value != Command.lastTab else {
            return tabs.last
        }
        return value.flatMap { Int($0) }.flatMap { tabs.indices.contains($0 - 1) ? tabs[$0 - 1] : nil }
    }

    @objc func showNextEditor(_: Any?) {
        area.focusNeighbor(1)
    }

    @objc func showPreviousEditor(_: Any?) {
        area.focusNeighbor(-1)
    }

    // MARK: The project

    @objc func showProjectWindow(_: Any?) {
        ProjectWindows.shared.window(of: project)?.window?.makeKeyAndOrderFront(nil)
    }

    @objc func focusFileTree(_: Any?) {
        showProjectWindow(nil)
        ProjectWindows.shared.window(of: project)?.split.focusTree()
    }

    @objc func revealOpenFile(_ sender: Any?) {
        guard let tab = tab(for: sender) else {
            return
        }
        focusFileTree(nil)
        ProjectWindows.shared.window(of: project)?.split.pane.reveal(tab.path)
    }

    @objc func copyPath(_ sender: Any?) {
        copy(tab(for: sender)?.path)
    }

    @objc func copyRelativePath(_ sender: Any?) {
        copy(tab(for: sender)?.path.relative(to: project.project.path))
    }

    private func copy(_ path: String?) {
        guard let path else {
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
    }

    // MARK: The text

    @objc func goToLine(_: Any?) {
        guard let editor = area.front?.editor, let window else {
            return
        }
        let current = editor.canvas.document.place(of: editor.canvas.textView.primarySelection().head)
        let field = NSTextField(string: "\(current.line + 1):\(current.column + 1)")
        field.frame = NSRect(x: 0, y: 0, width: 160, height: 24)
        let alert = NSAlert()
        alert.messageText = String(localized: "Go to Line")
        alert.informativeText = String(localized: "A line, or a line and column such as 12:5.")
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "Go"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] response in
            let numbers = field.stringValue.split(separator: ":").map { Int64($0.trimmingCharacters(in: .whitespaces)) }
            guard response == .alertFirstButtonReturn, let first = numbers.first, let line = first else {
                return
            }
            let column = numbers.count > 1 ? numbers[1] ?? 1 : 1
            self?.go(to: EditorPosition.Place(line: line - 1, column: column - 1))
        }
    }

    private func go(to place: EditorPosition.Place) {
        guard let canvas = area.front?.editor?.canvas else {
            return
        }
        let offset = canvas.document.offset(of: place)
        canvas.select { $0.setSelection(offset, offset) }
        canvas.didMoveSelection()
        area.front?.focus()
    }

    @objc func setLanguage(_ sender: NSMenuItem) {
        guard let file, let value = sender.representedObject as? String else {
            return
        }
        file.highlight(as: .withId(std.string(value)))
        statusBar.update()
    }

    @objc func setIndentation(_ sender: NSMenuItem) {
        guard let file, let value = sender.representedObject as? String else {
            return
        }
        var indentation = file.document.indentation()
        indentation.usesTabs = value == "tabs"
        indentation.columns = Int32(value) ?? indentation.tabColumns
        file.setIndentation(indentation)
        statusBar.update()
    }

    @objc func convertLineEndings(_ sender: NSMenuItem) {
        guard let file, let value = sender.representedObject as? String,
              let name = LineEndingName(rawValue: value) else {
            return
        }
        file.edit { file.document.convertLineEndings(name.ending) }
        file.showText()
    }

    @objc func setEncoding(_ sender: NSMenuItem) {
        changeEncoding(sender, reread: false)
    }

    @objc func readAgain(_ sender: NSMenuItem) {
        changeEncoding(sender, reread: true)
    }

    private func changeEncoding(_ sender: NSMenuItem, reread: Bool) {
        guard let file, let encoding = sender.representedObject as? String else {
            return
        }
        Task {
            do {
                try await file.setEncoding(encoding, reread: reread)
            } catch is DocumentNotReady {
                FailureAlert.show(
                    String(localized: "The encoding couldn’t be changed"),
                    String(localized: "What you typed is still on its way to the runner. Try again in a moment."),
                    over: window
                )
            } catch {
                FailureAlert.show(String(localized: "The encoding couldn’t be changed"), error, over: window)
            }
        }
    }
}
#endif
