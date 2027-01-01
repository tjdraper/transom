#if os(macOS)
import AppKit
import TransomCore
import TransomKit

/// Reads a Markdown file, and makes what changed ready to be shown, both apart from the main thread.
nonisolated enum MarkdownReading {
    /// Laying out a longer file would hold up the app, which has to be done on the main thread.
    static let mostBytes = 1_000_000

    /// What's on screen.
    ///
    /// It's safe to send, since the core never changes a preview once it's made.
    struct Shown: @unchecked Sendable {
        let preview: transom.MarkdownPreview
        var fingerprints: [UInt64]
    }

    struct Update: Sendable {
        let shown: Shown
        /// The parts on screen that are replaced, and with what.
        let replaced: Range<Int>
        let parts: [MarkdownPart]
        /// Where each part starts in the file.
        let sources: [Int]
    }

    struct Request: Sendable {
        let text: DocumentText
        let look: MarkdownLook
        /// For each part on screen, the `<details>` that someone opened or closed.
        let toggled: [Set<Int>]
        /// What's on screen, unless all of it has to be made again, as in another look.
        let shown: Shown?
        let isAllNew: Bool
        /// Where the cursor is in the file, for editing, and both ends of everything that's selected.
        var cursor = 0
        var ends: [Int] = []
        /// Whether the block with the cursor is shown as its code.
        var isBlockAsCode = false
    }

    @concurrent
    static func read(_ request: Request) async -> Update {
        readNow(request)
    }

    static func readNow(_ request: Request) -> Update {
        let preview: transom.MarkdownPreview = if request.look.isEditing {
            transom.MarkdownPreview.readForEditing(
                request.shown?.preview, request.text.rope, .init(value: Int64(request.cursor)),
                request.isBlockAsCode
            )
        } else if let earlier = request.shown?.preview {
            transom.MarkdownPreview.readAfter(earlier, request.text.rope)
        } else {
            transom.MarkdownPreview.read(request.text.rope)
        }
        let all = (0 ..< preview.partCount()).map { preview.part($0) }
        let fingerprints = all.map(\.fingerprint)
        let old = request.isAllNew ? [] : request.shown?.fingerprints ?? []
        let same = zip(old, fingerprints).prefix { $0 == $1 }.count
        let rest = min(old.count, fingerprints.count) - same
        let sameEnd = min(zip(old.reversed(), fingerprints.reversed()).prefix { $0 == $1 }.count, rest)
        let count = request.isAllNew ? request.shown?.fingerprints.count ?? 0 : old.count
        let parts = (same ..< fingerprints.count - sameEnd).map { index in
            MarkdownBuilder.part(
                Int32(index), of: preview, look: request.look,
                toggled: index < count - sameEnd ? request.toggled[index] : [],
                cursors: request.look.isEditing ? [request.cursor] + request.ends : []
            )
        }
        return Update(
            shown: Shown(preview: preview, fingerprints: fingerprints),
            replaced: same ..< count - sameEnd, parts: parts, sources: all.map { Int($0.source.start.value) }
        )
    }
}
#endif
