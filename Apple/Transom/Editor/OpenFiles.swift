#if os(macOS)
import TransomKit

/// The files open on one runner. Its client follows each file once, so every tab that shows one shares
/// it, even from two projects.
final class OpenFiles {
    private(set) var all: [OpenFile] = []

    /// How many bytes of text they have.
    var size: Int {
        all.reduce(0) { $0 + $1.size }
    }

    /// The file at a path, opened now unless it is already.
    ///
    /// `isAsked` is for one that a person has said to open, however large it is.
    func open(_ path: String, for tab: FileTab, on runner: Runner, isAsked: Bool) -> OpenFile {
        // Byte for byte, since Linux takes two ways of writing a letter as two files.
        let file = all.first { $0.path.utf8.elementsEqual(path.utf8) } ?? {
            let file = OpenFile(path: path, on: runner, isAsked: isAsked)
            all.append(file)
            return file
        }()
        file.join(tab)
        return file
    }

    func closed(_ file: OpenFile) {
        all.removeAll { $0 === file }
    }

    /// Moves a file's tabs to the one that turned out to be the same, under another path.
    func join(_ file: OpenFile, to link: DocumentLink) {
        guard let other = all.first(where: { $0.link === link && $0 !== file }) else {
            return
        }
        other.commands += file.commands
        file.commands = []
        for tab in file.tabs {
            tab.move(to: other)
        }
    }
}
#endif
