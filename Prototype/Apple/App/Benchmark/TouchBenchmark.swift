#if os(iOS)
import TransomCore
import UIKit

final class BenchmarkController: UIViewController {
    private let usesTextKit: Bool
    private let output: String
    private let log = UITextView()

    init(usesTextKit: Bool, output: String) {
        self.usesTextKit = usesTextKit
        self.output = output
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used from a nib") }

    func run() async {
        UIApplication.shared.isIdleTimerDisabled = true
        view.backgroundColor = .systemBackground
        var results: [BenchmarkResult] = []
        for file in BenchmarkRunner.files {
            let path = URL.documentsDirectory.appending(path: file).path
            for isWrapping in [false, true] {
                let subject: TouchSubject = usesTextKit ? TouchTextKitSubject() : TouchCoreTextSubject()
                subject.view.frame = view.bounds.inset(by: view.safeAreaInsets)
                view.addSubview(subject.view)
                subject.view.layoutIfNeeded()
                if let result = await BenchmarkRunner.measure(subject, path: path, isWrapping: isWrapping) {
                    results.append(result)
                    print(result.summary)
                    let encoder = JSONEncoder()
                    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                    try? encoder.encode(results).write(to: .documentsDirectory.appending(path: output))
                }
                subject.view.removeFromSuperview()
            }
        }
        show(results)
        print("Finished")
    }

    private func show(_ results: [BenchmarkResult]) {
        log.frame = view.bounds.inset(by: view.safeAreaInsets)
        log.isEditable = false
        log.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
        log.text = results.map(\.summary).joined(separator: "\n")
        view.addSubview(log)
    }
}

private class TouchSubject: BenchmarkSubject {
    let name: String
    let view: UIView
    var isWrapping = false

    init(name: String, view: UIView) {
        self.name = name
        self.view = view
    }

    func open(path: String) -> Bool { false }
    func placeCaret(fraction: Double) {}
    func type(_ character: String) {}
    func scroll(rows: Double) {}
    func scrollToTop() {}

    func flush() {
        view.layoutIfNeeded()
        CATransaction.flush()
    }

    func makeDisplayLink(target: Any, selector: Selector) -> CADisplayLink {
        CADisplayLink(target: target, selector: selector)
    }
}

private final class TouchCoreTextSubject: TouchSubject {
    private let editor = TouchEditorView(model: EditorModel())
    override var isWrapping: Bool { didSet { editor.isWrapping = isWrapping } }

    init() {
        super.init(name: "Core Text", view: editor)
    }

    override func open(path: String) -> Bool {
        let isOpen = editor.model.open(path: path)
        editor.refresh()
        return isOpen
    }

    override func placeCaret(fraction: Double) {
        editor.canvas.becomeFirstResponder()
        let document = editor.model.document
        let line = transom.LineIndex(value: Int64(Double(document.lines()) * fraction))
        let middle = transom.ByteOffset(value: (document.startOf(line).value + document.endOf(line).value) / 2)
        document.setSelection(middle, middle)
        editor.refresh(revealing: middle)
    }

    override func type(_ character: String) { editor.canvas.insertText(character) }
    override func scroll(rows: Double) { editor.scrollRows(rows) }
    override func scrollToTop() { editor.scrollRows(-1e12) }
}

/// The system's own editor, `UITextView` on TextKit 2, with no highlighting to slow it down.
private final class TouchTextKitSubject: TouchSubject {
    private let textView = UITextView(usingTextLayoutManager: true)

    init() {
        super.init(name: "TextKit 2", view: textView)
        textView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        textView.autocorrectionType = .no
        textView.spellCheckingType = .no
        textView.smartQuotesType = .no
    }

    override func open(path: String) -> Bool {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return false }
        if !isWrapping {
            let longest = text.utf8.split(separator: UInt8(ascii: "\n")).map(\.count).max() ?? 0
            textView.textContainer.widthTracksTextView = false
            textView.textContainer.size = CGSize(width: max(CGFloat(longest + 4) * 8, view.bounds.width), height: 1e9)
        }
        textView.text = text
        return true
    }

    override func placeCaret(fraction: Double) {
        textView.becomeFirstResponder()
        textView.selectedRange = NSRange(location: Int(Double((textView.text as NSString).length) * fraction), length: 0)
        textView.scrollRangeToVisible(textView.selectedRange)
    }

    override func type(_ character: String) { textView.insertText(character) }
    override func scroll(rows: Double) { textView.contentOffset.y += rows * 18 }
    override func scrollToTop() { textView.contentOffset = .zero }
}
#endif
