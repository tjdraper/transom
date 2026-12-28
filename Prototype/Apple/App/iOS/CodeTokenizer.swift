#if os(iOS)
import TransomCore
import UIKit

/// Finds words by the editor's own rules. UIKit's looks past the end of a line for the next one, so
/// a tap to the right of a short line would land on a line below it.
final class CodeTokenizer: UITextInputStringTokenizer {
    private weak var canvas: TouchTextCanvas?

    init(canvas: TouchTextCanvas) {
        self.canvas = canvas
        super.init(textInput: canvas)
    }

    private func isForward(_ direction: UITextDirection) -> Bool {
        direction.rawValue == UITextStorageDirection.forward.rawValue
            || direction.rawValue == UITextLayoutDirection.right.rawValue
            || direction.rawValue == UITextLayoutDirection.down.rawValue
    }

    private func byte(_ position: UITextPosition, in document: transom.Document) -> transom.ByteOffset {
        document.byte(transom.Utf16Offset(value: Int64((position as? TextPosition)?.offset ?? 0)))
    }

    override func rangeEnclosingPosition(
        _ position: UITextPosition, with granularity: UITextGranularity, inDirection direction: UITextDirection
    ) -> UITextRange? {
        guard granularity == .word, let document = canvas?.document else {
            return super.rangeEnclosingPosition(position, with: granularity, inDirection: direction)
        }
        let word = document.wordBeside(byte(position, in: document), !isForward(direction))
        return word.start < word.end ? TextRange(document.nsRange(word.start, word.end)) : nil
    }

    override func isPosition(
        _ position: UITextPosition, atBoundary granularity: UITextGranularity, inDirection direction: UITextDirection
    ) -> Bool {
        guard granularity == .word, let document = canvas?.document else {
            return super.isPosition(position, atBoundary: granularity, inDirection: direction)
        }
        let offset = byte(position, in: document)
        let before = document.wordBeside(offset, true)
        let after = document.wordBeside(offset, false)
        return isForward(direction)
            ? before.start < before.end && before.end == offset : after.start < after.end && after.start == offset
    }

    override func isPosition(
        _ position: UITextPosition, withinTextUnit granularity: UITextGranularity,
        inDirection direction: UITextDirection
    ) -> Bool {
        guard granularity == .word else {
            return super.isPosition(position, withinTextUnit: granularity, inDirection: direction)
        }
        return rangeEnclosingPosition(position, with: granularity, inDirection: direction) != nil
    }

    override func position(
        from position: UITextPosition, toBoundary granularity: UITextGranularity,
        inDirection direction: UITextDirection
    ) -> UITextPosition? {
        guard granularity == .word, let document = canvas?.document else {
            return super.position(from: position, toBoundary: granularity, inDirection: direction)
        }
        let edge = document.wordEdge(byte(position, in: document), isForward(direction))
        return TextPosition(Int(document.utf16(edge).value))
    }
}
#endif
