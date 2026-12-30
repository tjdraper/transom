#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

/// Lets the Services menu take the selected text, and put its own in place of it.
extension EditorCanvas: @preconcurrency NSServicesMenuRequestor {
    override func validRequestor(
        forSendType sendType: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?
    ) -> Any? {
        let canSend = sendType == nil || (sendType == .string && !textView.copiesWholeLines())
        let canReturn = returnType == nil || (returnType == .string && file.isReady)
        return canSend && canReturn ? self : super.validRequestor(forSendType: sendType, returnType: returnType)
    }

    func writeSelection(to pasteboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        guard types.contains(.string), !textView.copiesWholeLines(), !textView.isSelectionMissing() else {
            return false
        }
        pasteboard.clearContents()
        return pasteboard.setString(String(textView.selectedText()), forType: .string)
    }

    func readSelection(from pasteboard: NSPasteboard) -> Bool {
        guard file.isReady, let string = pasteboard.string(forType: .string) else {
            return false
        }
        edit { $0.pasteAsIs(std.string(string)) }
        return true
    }
}
#endif
