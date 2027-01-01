#if os(macOS)
import AppKit
import TransomCore

/// One block of a Markdown file that isn't inside another, ready to be shown, with where everything in it is from.
///
/// It's safe to send, since nothing changes its text once it's made.
nonisolated struct MarkdownPart: @unchecked Sendable {
    /// Some text on screen that's from one place in the file. Both count from where the part starts, one in UTF-16
    /// units and the other in bytes.
    struct Piece {
        var place: NSRange
        var source: Range<Int>
        let isVerbatim: Bool
        /// For a mark, what it belongs to.
        var span: Range<Int>?
        /// Whether it's what the image before it is written with, which that image has as its source too.
        var isImageCode = false
        /// Whether it isn't in the file, such as the way back from a footnote. The cursor goes in front of it.
        var isAdded: Bool { source.isEmpty && !isVerbatim && place.length > 0 }
    }

    /// A paragraph, or anything else that's a block of its own.
    struct Leaf {
        /// How many blocks come before it in the part.
        let block: Int
        var place: NSRange
        var source: Range<Int>
    }

    let id = UUID()
    let fingerprint: UInt64
    /// As it was made. What's typed since is only on screen.
    let text: NSAttributedString
    var length: Int
    var pieces: [Piece]
    var leaves: [Leaf]
    /// What has fences or code that only shows while the cursor is in it, and which of that does.
    let written: Written
    /// How far it goes in the file.
    var sourceLength: Int
    /// Footnotes come last, wherever they're written.
    let isFootnote: Bool

    struct Written: Equatable {
        var sources: [Range<Int>] = []
        var shown: Set<Int> = []
        /// Those that are whole blocks, whose code shows in place of what they look like.
        var whole: Set<Int> = []
        /// The block that's shown as its code since that was asked for.
        var chosen: Range<Int>?
        /// Those that have one of some places in them.
        func around(_ places: [Int]) -> Set<Int> {
            Set(sources.indices.filter { index in
                places.contains { sources[index].lowerBound <= $0 && $0 <= sources[index].upperBound }
            })
        }
    }

    init(
        _ part: transom.PreviewPart, text: NSAttributedString, pieces: [Piece], leaves: [Leaf],
        written: Written = Written()
    ) {
        self.written = written
        sourceLength = Int(part.source.end.value - part.source.start.value)
        isFootnote = part.isFootnote
        fingerprint = part.fingerprint
        self.text = text
        length = text.length
        self.pieces = pieces
        self.leaves = leaves
    }
}

/// A whole file's parts, which know where they are.
struct MarkdownParts {
    var parts: [MarkdownPart] = []
    /// For each, the `<details>` that someone opened or closed.
    private(set) var toggled: [Set<Int>] = []
    /// Where each part is in the text on screen, and the end of the last.
    var places: [Int] = [0]
    /// Where each part starts in the file, in bytes.
    var sources: [Int] = []

    /// Takes in a new reading, and returns what it replaces on screen.
    mutating func replace(_ range: Range<Int>, with new: [MarkdownPart], sources: [Int]) -> NSRange {
        let start = places[range.lowerBound]
        let replaced = NSRange(location: start, length: places[range.upperBound] - start)
        let kept = new.indices.map { $0 < range.count ? toggled[range.lowerBound + $0] : [] }
        parts.replaceSubrange(range, with: new)
        toggled.replaceSubrange(range, with: kept)
        self.sources = sources
        places = [0]
        for part in parts {
            places.append((places.last ?? 0) + part.length)
        }
        return replaced
    }

    mutating func toggle(_ details: Int, inPart index: Int) {
        toggled[index].formSymmetricDifference([details])
    }

    /// The part that a place in the file is in, or the last one before it.
    func part(ofSource source: Int) -> Int {
        let firstNote = parts.partitionPoint { !$0.isFootnote }
        let note = parts.indices[firstNote...].first {
            sources[$0] <= source && source <= sources[$0] + parts[$0].sourceLength
        }
        return note ?? max(sources[..<firstNote].partitionPoint { $0 <= source } - 1, 0)
    }

    func part(at place: Int) -> Int? {
        let after = places.partitionPoint { $0 <= place }
        return parts.indices.contains(after - 1) ? after - 1 : nil
    }

    /// Where in the file a place on screen is from, in bytes.
    func source(at place: Int, in text: NSString) -> Int? {
        guard let index = part(at: place) else {
            return nil
        }
        let part = parts[index], inside = place - places[index]
        let after = part.pieces.partitionPoint { $0.place.location <= inside }
        // What has no place of its own, such as a bullet, goes with what follows it.
        let nearest = part.pieces.indices.contains(after - 1) && NSMaxRange(part.pieces[after - 1].place) >= inside
            ? after - 1 : min(after, part.pieces.count - 1)
        guard part.pieces.indices.contains(nearest) else {
            return sources[index]
        }
        let piece = part.pieces[nearest]
        guard piece.isVerbatim, inside > piece.place.location else {
            // After something such as an image, and not in front of it.
            let isAfter = inside > piece.place.location && inside >= NSMaxRange(piece.place)
            return sources[index] + (isAfter ? piece.source.upperBound : piece.source.lowerBound)
        }
        let units = min(inside - piece.place.location, piece.place.length)
        let start = places[index] + piece.place.location
        let bytes = text.substring(with: NSRange(location: start, length: units)).utf8.count
        return sources[index] + min(piece.source.lowerBound + bytes, piece.source.upperBound)
    }

    struct Block {
        let place: NSRange
        let source: Range<Int>
    }

    /// Every block with text in it, in the order they're in the file. Footnotes come last on screen, wherever they
    /// are in the file, so those are left out.
    var blocksInOrder: [Block] {
        var found: [Block] = []
        for (index, part) in parts.enumerated() {
            for leaf in part.leaves {
                let source = leaf.source.lowerBound + sources[index] ..< leaf.source.upperBound + sources[index]
                guard source.lowerBound >= found.last?.source.lowerBound ?? 0 else {
                    continue
                }
                let place = NSRange(location: leaf.place.location + places[index], length: leaf.place.length)
                found.append(Block(place: place, source: source))
            }
        }
        return found
    }

    /// The text of the block that a name in the file belongs to.
    func place(ofBlock block: Int, inPart index: Int) -> NSRange? {
        guard parts.indices.contains(index) else {
            return nil
        }
        let part = parts[index]
        let place = (part.leaves.first { $0.block >= block } ?? part.leaves.last)?.place
        return NSRange(location: places[index] + (place?.location ?? 0), length: place?.length ?? 0)
    }
}

nonisolated extension RandomAccessCollection {
    /// How many come first of those that a test is true of, when they all come before the others.
    func partitionPoint(where isBefore: (Element) -> Bool) -> Int {
        var low = 0, high = count
        while low < high {
            let middle = (low + high) / 2
            if isBefore(self[index(startIndex, offsetBy: middle)]) {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }
}
#endif
