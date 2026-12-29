#if os(macOS)
import AppKit
import TransomKit

/// What a tab shows beside the tree: a file, why it can't be opened, or nothing yet, with the status bar
/// below.
final class TabContentViewController: NSViewController {
    weak var tab: TabWindowController?
    let statusBar: StatusBar
    private(set) var editor: EditorView?
    private var file: OpenFile?
    private let place = NSView()
    private let message = NSTextField(wrappingLabelWithString: "")
    private let tryAgain = NSButton(title: String(localized: "Try Again"), target: nil, action: nil)
    private var wantsFocus = false

    init(project: OpenProject) {
        statusBar = StatusBar(project: project)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("Not used from a nib")
    }

    override func loadView() {
        message.alignment = .center
        message.textColor = .secondaryLabelColor
        message.font = .preferredFont(forTextStyle: .title3)
        tryAgain.target = self
        tryAgain.action = #selector(openAgain)
        tryAgain.isHidden = true
        let notice = NSStackView(views: [message, tryAgain])
        notice.orientation = .vertical

        let container = NSView()
        for view in [notice, place, statusBar] {
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
        }
        let safeArea = container.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            place.topAnchor.constraint(equalTo: safeArea.topAnchor),
            place.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            place.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            place.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            statusBar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            notice.centerXAnchor.constraint(equalTo: place.centerXAnchor),
            notice.centerYAnchor.constraint(equalTo: place.centerYAnchor),
            notice.widthAnchor.constraint(lessThanOrEqualTo: place.widthAnchor, constant: -60),
        ])
        view = container
        showNothing()
    }

    func show(_ file: OpenFile) {
        loadViewIfNeeded()
        self.file = file
        statusBar.file = file
        message.stringValue = ""
        file.onTextChange = { [weak self] in
            self?.textChanged()
        }
    }

    func showNothing() {
        file = nil
        statusBar.file = nil
        editor?.removeFromSuperview()
        editor = nil
        tryAgain.isHidden = true
        message.stringValue = String(localized: "No file is open.")
    }

    func statusChanged() {
        guard let file else {
            return
        }
        // Once there's text to show, the status bar says what's wrong.
        if !file.hasText, let refusal = file.status.refusal {
            message.stringValue = FailureText.text(for: refusal)
            tryAgain.isHidden = false
        } else {
            message.stringValue = ""
            tryAgain.isHidden = true
        }
        statusBar.update()
    }

    func focusEditor() {
        guard let editor else {
            wantsFocus = true
            return
        }
        view.window?.makeFirstResponder(editor.canvas)
    }

    private func textChanged() {
        if editor == nil, let file, file.hasText {
            let editor = EditorView(file: file)
            editor.frame = place.bounds
            editor.autoresizingMask = [.width, .height]
            place.addSubview(editor)
            self.editor = editor
            editor.onMove = { [weak self] in
                self?.statusBar.update()
                self?.tab?.invalidateRestorableState()
            }
            if wantsFocus {
                wantsFocus = false
                focusEditor()
            }
        }
        editor?.refresh()
        statusBar.update()
    }

    @objc private func openAgain() {
        file?.openAgain()
    }
}
#endif
