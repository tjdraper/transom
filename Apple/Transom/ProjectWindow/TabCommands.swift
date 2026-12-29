#if os(macOS)
import AppKit
import TransomCore
import TransomKit

/// What the commands about a tab and its file do.
extension TabWindowController: NSMenuItemValidation {
    private static let needingAReadyFile: Set<Selector> = [
        #selector(goToLine(_:)), #selector(setIndentation(_:)), #selector(convertLineEndings(_:)),
        #selector(setEncoding(_:)), #selector(readAgain(_:)),
    ]

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let action = item.action else {
            return true
        }
        item.state = isChosen(action, item.representedObject as? String) ? .on : .off
        if Self.needingAReadyFile.contains(action) {
            return file?.isReady == true
        }
        switch action {
        case #selector(saveAll(_:)):
            return hasUnsaved
        case #selector(closeOtherTabs(_:)):
            return window?.tabbedWindows?.contains { $0 !== window } == true
        case #selector(reopenClosedTab(_:)):
            return ProjectWindows.shared.canReopenTab(in: project)
        case #selector(togglePin(_:)):
            item.title = isPinned ? String(localized: "Unpin Tab") : String(localized: "Pin Tab")
            return path != nil
        case #selector(revealOpenFile(_:)):
            return path?.isInside(project.project.path) == true
        default:
            return true
        }
    }

    private func isChosen(_ action: Selector, _ value: String?) -> Bool {
        guard let file, file.isReady, let value else {
            return false
        }
        switch action {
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

    private var hasUnsaved: Bool {
        !project.unsaved.isEmpty || ProjectWindows.shared.tabs(of: project).contains { $0.file?.isUnsaved == true }
    }

    // MARK: Saving

    /// Saves every file of the project with unsaved changes, open or not (§5 of the plan).
    @objc func saveAll(_: Any?) {
        guard project.runner.isConnected else {
            FailureAlert.show(
                String(localized: "Nothing can be saved right now"),
                String(localized: """
                \(project.runner.name) can’t be reached. Your changes are kept on this Mac until it’s back.
                """),
                over: window
            )
            return
        }
        let files = ProjectWindows.shared.tabs(of: project).compactMap(\.file)
        for file in files {
            file.commitComposing()
        }
        let links = files.filter(\.isUnsaved).compactMap(\.link)
        let open = files.compactMap(\.link)
        Task { [client = project.runner.client, id = project.project.id] in
            await client.save(links)
            do {
                let refused = try await client.saveOthers(inProject: id, except: open)
                if let first = refused.first {
                    let title = String(localized: "“\(first.path.lastPathComponent)” couldn’t be saved")
                    FailureAlert.show(title, first.error, over: window)
                }
            } catch {
                FailureAlert.show(String(localized: "Not everything could be saved"), error, over: window)
            }
        }
    }

    // MARK: Tabs

    @objc func closeTab(_: Any?) {
        let isAlone = (window?.tabbedWindows?.count ?? 1) < 2
        if isAlone, path != nil {
            closeFile()
        } else {
            window?.performClose(nil)
        }
    }

    /// Leaves pinned tabs open.
    @objc func closeOtherTabs(_: Any?) {
        for other in window?.tabbedWindows ?? [] where other !== window {
            if let tab = other.windowController as? TabWindowController, !tab.isPinned {
                other.performClose(nil)
            }
        }
    }

    @objc func reopenClosedTab(_: Any?) {
        ProjectWindows.shared.reopenTab(in: project, from: self)
    }

    /// Pinned tabs go before the others.
    @objc func togglePin(_: Any?) {
        isPinned.toggle()
        guard let window, let group = window.tabGroup, group.windows.count > 1 else {
            return
        }
        let pinned = group.windows.filter {
            $0 !== window && ($0.windowController as? TabWindowController)?.isPinned == true
        }
        group.removeWindow(window)
        group.insertWindow(window, at: pinned.count)
        group.selectedWindow = window
        focusEditor()
    }

    // MARK: The tree

    @objc func focusFileTree(_: Any?) {
        split.focusTree()
    }

    @objc func revealOpenFile(_: Any?) {
        if let path {
            split.pane?.reveal(path)
            split.focusTree()
        }
    }

    // MARK: The text

    @objc func goToLine(_: Any?) {
        guard let file, let window else {
            return
        }
        let current = file.document.place(of: file.document.primarySelection().head)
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
        guard let file else {
            return
        }
        file.select { document in
            let offset = document.offset(of: place)
            document.setSelection(offset, offset)
        }
        split.content.editor?.refresh(revealing: file.document.primarySelection().head)
        focusEditor()
    }

    @objc func setIndentation(_ sender: NSMenuItem) {
        guard let file, let value = sender.representedObject as? String else {
            return
        }
        var indentation = transom.Indentation()
        indentation.usesTabs = value == "tabs"
        indentation.columns = Int32(value) ?? 4
        file.document.setIndentation(indentation)
        split.content.statusBar.update()
    }

    @objc func convertLineEndings(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String, let name = LineEndingName(rawValue: value) else {
            return
        }
        file?.edit { $0.convertLineEndings(name.ending) }
        split.content.editor?.refresh()
        split.content.statusBar.update()
    }

    @objc func setEncoding(_ sender: NSMenuItem) {
        changeEncoding(sender, reread: false)
    }

    @objc func readAgain(_ sender: NSMenuItem) {
        changeEncoding(sender, reread: true)
    }

    private func changeEncoding(_ sender: NSMenuItem, reread: Bool) {
        guard let link = file?.link, let encoding = sender.representedObject as? String else {
            return
        }
        Task { [client = project.runner.client] in
            do {
                try await client.setEncoding(encoding, reread: reread, of: link)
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
