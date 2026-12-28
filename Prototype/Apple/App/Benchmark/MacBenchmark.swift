#if os(macOS)
import AppKit
import TransomCore

final class MacBenchmark {
    private let folder: String
    private let output: String?
    private let usesTextKit: Bool
    static var screen: NSScreen?
    private(set) var frameRates = ""
    private(set) var results: [BenchmarkResult] = []

    init(folder: String, output: String?, usesTextKit: Bool) {
        self.folder = folder
        self.output = output
        self.usesTextKit = usesTextKit
    }

    func run() async {
        NSApplication.shared.activate()
        frameRates = await MacFrameRateCheck(path: "\(folder)/\(BenchmarkRunner.files[0])").run()
        print(frameRates)
        for file in BenchmarkRunner.files {
            for isWrapping in [false, true] {
                await measure(usesTextKit ? TextKitSubject() : CoreTextSubject(), file: file, isWrapping: isWrapping)
            }
        }
    }

    private func measure(_ subject: MacSubject, file: String, isWrapping: Bool) async {
        let window = Self.open(subject, title: "\(subject.name): \(file)")
        if let result = await BenchmarkRunner.measure(subject, path: "\(folder)/\(file)", isWrapping: isWrapping) {
            results.append(result)
            print(result.summary)
            save()
        }
        window.close()
    }

    static func open(_ subject: MacSubject, title: String, on screen: NSScreen? = nil) -> NSWindow {
        let window = MacAppDelegate.makeWindow(title: title)
        subject.install(in: window)
        window.center()
        // A new window opens on the first screen, which may not be the fast one.
        if let area = (screen ?? Self.screen)?.visibleFrame {
            window.setFrameOrigin(NSPoint(x: area.midX - window.frame.width / 2, y: area.midY - window.frame.height / 2))
        }
        window.makeKeyAndOrderFront(nil)
        subject.flush()
        return window
    }

    private func save() {
        guard let output else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(results).write(to: URL(filePath: output))
    }
}

class MacSubject: BenchmarkSubject {
    var name: String { "" }
    var isWrapping = false
    weak var window: NSWindow?
    var typingView: NSView? { nil }

    init() {}

    func install(in window: NSWindow) { self.window = window }
    func open(path: String) -> Bool { false }
    func placeCaret(fraction: Double) {}
    func scroll(rows: Double) {}
    func scrollToTop() {}

    func type(_ character: String) {
        guard let window,
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: character,
                charactersIgnoringModifiers: character, isARepeat: false, keyCode: 0)
        else { return }
        window.sendEvent(event)
    }

    func flush() {
        window?.layoutIfNeeded()
        window?.displayIfNeeded()
        CATransaction.flush()
    }

    func makeDisplayLink(target: Any, selector: Selector) -> CADisplayLink {
        guard let view = window?.contentView else { fatalError("Not in a window") }
        return view.displayLink(target: target, selector: selector)
    }
}

final class CoreTextSubject: MacSubject {
    override var name: String { "Core Text" }
    let editor = MacEditorView(model: EditorModel())
    override var isWrapping: Bool { didSet { editor.isWrapping = isWrapping } }

    override func install(in window: NSWindow) {
        super.install(in: window)
        window.contentView = editor
        window.makeFirstResponder(editor.canvas)
    }

    override func open(path: String) -> Bool {
        let isOpen = editor.model.open(path: path)
        editor.refresh()
        return isOpen
    }

    override func placeCaret(fraction: Double) {
        let document = editor.model.document
        let line = transom.LineIndex(value: Int64(Double(document.lines()) * fraction))
        let start = document.startOf(line)
        let middle = transom.ByteOffset(value: (start.value + document.endOf(line).value) / 2)
        let position = document.position(middle)
        document.setSelection(middle, middle)
        _ = position
        editor.refresh(revealing: middle)
    }

    override func scroll(rows: Double) { editor.scrollRows(rows) }
    override func scrollToTop() { editor.scrollRows(-1e12) }
}

/// The system's own editor, `NSTextView` on TextKit 2, with no highlighting to slow it down.
private final class TextKitSubject: MacSubject {
    override var name: String { "TextKit 2" }
    private let textView = NSTextView(usingTextLayoutManager: true)
    private let scrollView = NSScrollView()

    override func install(in window: NSWindow) {
        super.install(in: window)
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.documentView = textView
        window.contentView = scrollView
        textView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.maxSize = NSSize(width: 1e7, height: 1e9)
        textView.isVerticallyResizable = true
        let isWrapping = isWrapping
        textView.isHorizontallyResizable = false
        textView.textContainer?.widthTracksTextView = isWrapping
        textView.autoresizingMask = isWrapping ? [.width] : []
        textView.frame = scrollView.bounds
        window.makeFirstResponder(textView)
    }

    override var isWrapping: Bool { didSet { if let window { install(in: window) } } }

    override func open(path: String) -> Bool {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return false }
        if !isWrapping {
            // Letting the view find its own width makes it lay out the whole file for every frame.
            let longest = text.utf8.split(separator: UInt8(ascii: "\n")).map(\.count).max() ?? 0
            let width = max(CGFloat(longest + 4) * 8, scrollView.bounds.width)
            textView.textContainer?.size = NSSize(width: width, height: 1e9)
            textView.setFrameSize(NSSize(width: width, height: scrollView.bounds.height))
        }
        textView.string = text
        textView.textLayoutManager?.textViewportLayoutController.layoutViewport()
        return true
    }

    override func placeCaret(fraction: Double) {
        let length = (textView.string as NSString).length
        textView.setSelectedRange(NSRange(location: Int(Double(length) * fraction), length: 0))
        textView.scrollRangeToVisible(textView.selectedRange())
    }

    override func scroll(rows: Double) {
        let clip = scrollView.contentView
        clip.scroll(to: NSPoint(x: 0, y: clip.bounds.origin.y + rows * 18))
        scrollView.reflectScrolledClipView(clip)
    }

    override func scrollToTop() { textView.scroll(.zero) }
}
#endif
