#if os(macOS)
import CxxStdlib
import TransomCore
import TransomKit

/// Both versions of a file whose conflicts are being settled, and what's been chosen for each change.
final class ComparedVersions {
    /// What a person sees of one change, to know it again in a later version of the file.
    private struct Lines: Hashable {
        let mine: String
        let theirs: String
    }

    let text: DocumentText
    let settling: ConflictsToSettle
    let mine: transom.Document = transom.Document.create()
    let theirs: transom.Document = transom.Document.create()
    let changes: [transom.ComparedChange]
    private(set) var choices: [transom.ConflictChoice]
    private let comparison: transom.ConflictComparison

    init(_ text: DocumentText, _ settling: ConflictsToSettle, language: transom.Language) {
        self.text = text
        self.settling = settling
        var comparison = transom.ConflictComparison(text.rope)
        for conflict in settling.conflicts {
            let range = transom.ByteRange(start: conflict.start, end: conflict.end)
            comparison.add(range, std.string(conflict.other.text ?? ""))
        }
        self.comparison = comparison
        changes = (0 ..< comparison.count()).map { comparison.change($0) }
        choices = changes.map { _ in .Undecided }
        mine.showText(comparison.mine())
        theirs.showText(comparison.theirs())
        mine.highlight(language)
        theirs.highlight(language)
    }

    var chosenCount: Int {
        choices.count { $0 != .Undecided }
    }

    var isAllChosen: Bool {
        chosenCount == choices.count
    }

    func choose(_ choice: transom.ConflictChoice, for index: Int) {
        choices[index] = choice
    }

    /// Keeps what was chosen for each change that's still the same.
    func takeChoices(from old: ComparedVersions) {
        var known: [Lines: [transom.ConflictChoice]] = [:]
        for index in old.changes.indices.reversed() {
            known[old.lines(of: index), default: []].append(old.choices[index])
        }
        for index in changes.indices {
            choices[index] = known[lines(of: index)]?.popLast() ?? .Undecided
        }
    }

    private func lines(of index: Int) -> Lines {
        let change = changes[index]
        return Lines(
            mine: String(comparison.mine().string(change.mineBytes)),
            theirs: String(comparison.theirs().string(change.theirsBytes))
        )
    }

    /// What the choices make of the text.
    var chosenChanges: [Change] {
        choices.indices.filter { choices[$0] != .Mine && choices[$0] != .Undecided }.map { index in
            let change = comparison.textChange(Int64(index), choices[index])
            return Change(
                start: TransomKit.ByteOffset(Int(change.range.start.value)),
                end: TransomKit.ByteOffset(Int(change.range.end.value)), text: String(change.text)
            )
        }
    }
}
#endif
