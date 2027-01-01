#if os(macOS)
import CxxStdlib
import Foundation
import TransomCore
import TransomKit

extension OpenFile {
    /// Whether it's in no file until it's saved as one.
    var isScratch: Bool {
        status.state.isScratch
    }

    /// Goes back to the language that was chosen before a relaunch.
    fileprivate func restoreLanguage(_ id: String) {
        if chosenLanguage == nil {
            highlight(as: .withId(std.string(id)))
        }
    }
}

extension FileTab {
    /// Whether it's in no file until it's saved as one.
    var isScratch: Bool {
        if let file, !file.status.state.file.isEmpty {
            return file.isScratch
        }
        return returningScratch != nil || workspace.runner.scratchFiles.contains(path)
    }

    var scratchRecord: EditorAreaRecord.ScratchRecord {
        .init(language: file == nil ? returningScratch?.language : file?.chosenLanguage.map { String($0.id()) })
    }

    func restoreScratchLanguage(of file: OpenFile) {
        returningScratch?.language.map(file.restoreLanguage)
    }

    /// What its tab says under the pointer.
    var toolTip: String {
        if isScratch {
            return String(
                localized: "\(path.lastPathComponent) is a scratch file, kept by Transom until you save it"
            )
        }
        let shown = workspace.shownPath(of: path)
        return isDeleted ? String(localized: "\(shown) was deleted") : shown
    }

    /// Follows its file anew, for one that the client may have let go of.
    func reopen() {
        close()
        if let part, part.front === self {
            open()
            part.show(self)
        }
        part?.tabChanged(self)
    }
}

extension EditorArea {
    /// Closes a tab whose file is gone for good, so it can't be opened again.
    func discard(_ tab: FileTab) {
        tab.part?.take(tab)
        tab.close()
    }
}
#endif
