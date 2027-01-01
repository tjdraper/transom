#if os(macOS)
import CxxStdlib
import TransomCore
import TransomKit

extension OpenFile {
    /// How large a file is that can't be read between two frames.
    private static let largeToRead = 4 << 20
    private static let preparingAtMost = 5

    /// Makes the text as its `.editorconfig` files say it should be saved. A file that nobody has edited
    /// is left as it is. Nil when it can't be saved, or not without a person, for an automatic save.
    func prepareToSave(for reason: transom.SaveReason = .Asked) async -> DocumentToSave? {
        let isAutomatic = reason != .Asked
        if !isAutomatic {
            commitComposing()
        }
        guard let link else {
            return nil
        }
        guard isReady, isUnsaved || isScratch || isUntidy else {
            return DocumentToSave(link, isAutomatic: isAutomatic)
        }
        var encoding = ""
        var isPrepared = false
        for attempt in 0 ..< Self.preparingAtMost where !isPrepared {
            let reading = SaveReading(
                text: DocumentText(document.currentText()), settings: editorConfig, encoding: status.state.encoding
            )
            // Reading a large file takes longer than a frame. Someone can type meanwhile, and then it's read
            // again, though not for as long as they do.
            let isApart = size > Self.largeToRead && attempt < Self.preparingAtMost - 1
            let found = isApart ? await reading.doneApart() : reading.done()
            if isAutomatic, document.isComposing() {
                return nil
            }
            edit { isPrepared = document.prepareToSave(found.scan, reason) }
            encoding = String(found.encoding)
        }
        showText()
        // A save in a pause leaves some of it, and so does one while there's something to redo.
        isUntidy = reason == .Paused || (isAutomatic && document.canRedo())
        return DocumentToSave(
            link, encoding: hasChosenEncoding || encoding.isEmpty ? nil : encoding, isAutomatic: isAutomatic
        )
    }
}
#endif
