#if os(iOS)
import TransomCore
import UIKit

/// VoiceOver reads the text a line at a time through the reading protocol.
extension TouchTextCanvas: UIAccessibilityReadingContent {
    override var isAccessibilityElement: Bool {
        get { true }
        set {}
    }

    override var accessibilityLabel: String? {
        get { "Editor" }
        set {}
    }

    /// Gives VoiceOver the caret, the rotor's text editing, and typing feedback.
    override var accessibilityTextInputResponder: (any UITextInput)? {
        get { self }
        set {}
    }

    override var accessibilityValue: String? {
        get { accessibilityPageContent() }
        set {}
    }

    private func line(_ number: Int) -> (start: transom.ByteOffset, end: transom.ByteOffset) {
        let line = transom.LineIndex(value: Int64(number))
        return (document.startOf(line), document.endOf(line))
    }

    func accessibilityLineNumber(for point: CGPoint) -> Int {
        Int(document.lineOf(surface.offset(at: point)).value)
    }

    func accessibilityContent(forLineNumber lineNumber: Int) -> String? {
        let line = line(lineNumber)
        return document.string(in: document.nsRange(line.start, line.end))
    }

    func accessibilityFrame(forLineNumber lineNumber: Int) -> CGRect {
        let rects = surface.placed.filter { $0.info.line.value == Int64(lineNumber) }.map {
            CGRect(x: 0, y: $0.rowTop, width: bounds.width, height: surface.font.rowHeight)
        }
        let area = rects.reduce(CGRect.null) { $0.union($1) }
        return area.isNull ? .zero : UIAccessibility.convertToScreenCoordinates(area, in: self)
    }

    func accessibilityPageContent() -> String? {
        guard let first = surface.placed.first, let last = surface.placed.last else { return nil }
        return document.string(in: document.nsRange(first.info.start, last.info.end))
    }
}
#endif
