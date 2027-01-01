#if os(macOS)
import Foundation

/// Finds places on screen from those in the file, and takes in what's typed.
extension MarkdownParts {
    /// Where on screen a place in the file is. What has none is taken to the nearest text before it.
    func place(ofSource source: Int, in text: NSString) -> Int {
        let index = part(ofSource: source)
        guard parts.indices.contains(index) else {
            return 0
        }
        let inside = source - sources[index], pieces = parts[index].pieces
        // What an image is written with starts at the same place as the image, which comes first.
        guard let piece = pieces.last(where: {
            $0.source.lowerBound <= inside && inside <= $0.source.upperBound && !$0.isAdded
                && !($0.isImageCode && inside == $0.source.lowerBound)
        })
            ?? pieces.last(where: { $0.source.upperBound < inside && !$0.isAdded }) ?? pieces.first else {
            return places[index]
        }
        let start = places[index] + piece.place.location
        guard piece.isVerbatim, inside < piece.source.upperBound else {
            return start + (inside > piece.source.lowerBound ? piece.place.length : 0)
        }
        let shown = text.substring(with: NSRange(location: start, length: piece.place.length))
        return start + Self.units(in: shown, bytes: inside - piece.source.lowerBound)
    }

    /// The last place in the file that shows, or would with the cursor there.
    var sourceEnd: Int {
        guard let last = parts.last, let start = sources.last else {
            return 0
        }
        let ends = last.pieces.map(\.source.upperBound) + last.written.sources.map(\.upperBound)
        return start + (ends.max() ?? 0)
    }

    private static func units(in text: String, bytes: Int) -> Int {
        let end = text.utf8.index(text.startIndex, offsetBy: max(bytes, 0), limitedBy: text.endIndex) ?? text.endIndex
        return end.utf16Offset(in: text)
    }

    /// Where the cursor goes instead of a place that has none in the file, such as a bullet or the room below a table.
    func cursorPlace(near place: Int, isForward: Bool) -> Int? {
        guard let index = part(at: place) ?? parts.indices.last else {
            return nil
        }
        let inside = place - places[index]
        let isIn = parts[index].pieces.contains { $0.place.location <= inside && inside <= NSMaxRange($0.place) }
        guard !isIn else {
            return place
        }
        let forward = (index ..< parts.count).lazy.compactMap { [self] number in
            parts[number].pieces.first { $0.place.location + places[number] > place }
                .map { $0.place.location + places[number] }
        }.first
        let backward = (0 ... index).reversed().lazy.compactMap { [self] number in
            parts[number].pieces.last { NSMaxRange($0.place) + places[number] < place }
                .map { NSMaxRange($0.place) + places[number] }
        }.first
        return isForward ? forward ?? backward : backward ?? forward
    }

    /// Where an arrow key takes the cursor from `last`, when AppKit would take it to `place`. That can be the same
    /// place in the file, as from in front of an image to the start of what it's written with, and then it goes one
    /// further.
    func arrowPlace(near place: Int, from last: Int, isForward: Bool, in text: NSString) -> Int? {
        var found = cursorPlace(near: place, isForward: isForward)
        // A bullet or a number in front of a line's text is part of that line, until the cursor is at the line's start.
        let line = text.paragraphRange(for: NSRange(location: last, length: 0))
        if let above = found, above < line.location, place >= line.location,
           let start = cursorPlace(near: place, isForward: true), start < last {
            found = start
        }
        // To the end of a line that the cursor is at the end of already, apart from what isn't in the file.
        if isForward, place > last + 1, NSLocationInRange(place, line), isAfterAdded(place),
           source(at: place, in: text) == source(at: last, in: text) {
            return last
        }
        while let next = found, next != last, let source = source(at: next, in: text),
              self.place(ofSource: source, in: text) == last {
            guard isForward ? next < text.length : next > 0 else {
                return last
            }
            let character = text.rangeOfComposedCharacterSequence(at: isForward ? next : next - 1)
            found = cursorPlace(near: isForward ? NSMaxRange(character) : character.location, isForward: isForward)
            if found == next {
                return next
            }
        }
        return found
    }

    private func isAfterAdded(_ place: Int) -> Bool {
        guard let index = part(at: place) else {
            return false
        }
        return parts[index].pieces.contains { $0.isAdded && NSMaxRange($0.place) + places[index] == place }
    }

    struct Found {
        let place: NSRange
        let source: Range<Int>
        let isVerbatim: Bool
        let isMark: Bool
    }

    /// What's right before a place on screen, or right after it.
    func piece(beside place: Int, isBefore: Bool) -> Found? {
        guard let index = part(at: isBefore ? place - 1 : place) else {
            return nil
        }
        let inside = place - places[index]
        let found = parts[index].pieces.first {
            $0.place.length > 0 && (isBefore ? NSMaxRange($0.place) : $0.place.location) == inside
        }
        return found.map {
            Found(
                place: NSRange(location: $0.place.location + places[index], length: $0.place.length),
                source: $0.source.lowerBound + sources[index] ..< $0.source.upperBound + sources[index],
                isVerbatim: $0.isVerbatim, isMark: $0.span != nil
            )
        }
    }

    /// Takes in a change to plain text before the file has been read again, so that it's on screen right away.
    /// Returns the text it replaces there, or nil when it takes a reading to know what the change does.
    mutating func take(_ change: Range<Int>, with added: String, in text: NSString) -> (part: Int, place: NSRange)? {
        let index = part(ofSource: change.lowerBound)
        guard parts.indices.contains(index), sources[index] <= change.lowerBound, !added.contains(where: \.isNewline)
        else {
            return nil
        }
        let start = change.lowerBound - sources[index], end = change.upperBound - sources[index]
        guard let number = parts[index].pieces.firstIndex(where: {
            $0.isVerbatim && $0.span == nil && $0.source.lowerBound <= start && end <= $0.source.upperBound
                && (!$0.isImageCode || (start > $0.source.lowerBound && end < $0.source.upperBound))
        }) else {
            return nil
        }
        let piece = parts[index].pieces[number]
        let shown = text.substring(with: NSRange(
            location: places[index] + piece.place.location, length: piece.place.length
        ))
        let from = Self.units(in: shown, bytes: start - piece.source.lowerBound)
        let until = Self.units(in: shown, bytes: end - piece.source.lowerBound)
        let place = NSRange(location: piece.place.location + from, length: until - from)
        parts[index].grow(piece: number, at: start, bytes: added.utf8.count - (end - start),
                          units: added.utf16.count - place.length)
        for after in index + 1 ..< places.count {
            places[after] += added.utf16.count - place.length
        }
        for other in parts.indices where other != index && sources[other] > change.lowerBound {
            sources[other] += added.utf8.count - (end - start)
        }
        return (index, NSRange(location: place.location + places[index], length: place.length))
    }
}

private extension MarkdownPart {
    mutating func grow(piece number: Int, at byte: Int, bytes: Int, units: Int) {
        length += units
        let grown = pieces[number]
        for index in pieces.indices {
            if index == number {
                pieces[index].source = grown.source.lowerBound ..< grown.source.upperBound + bytes
                pieces[index].place.length += units
            } else if pieces[index].source == grown.source, grown.isImageCode {
                pieces[index].source = grown.source.lowerBound ..< grown.source.upperBound + bytes
            } else if index > number {
                pieces[index].source = grown.source.upperBound <= pieces[index].source.lowerBound
                    ? pieces[index].source.lowerBound + bytes ..< pieces[index].source.upperBound + bytes
                    : pieces[index].source
                pieces[index].place.location += units
            }
            if let span = pieces[index].span {
                let start = span.lowerBound >= grown.source.upperBound ? span.lowerBound + bytes : span.lowerBound
                let end = span.upperBound > byte ? span.upperBound + bytes : span.upperBound
                pieces[index].span = start ..< max(end, start)
            }
        }
        for index in leaves.indices {
            let leaf = leaves[index]
            if leaf.place.location > grown.place.location {
                leaves[index].place.location += units
                leaves[index].source = leaf.source.lowerBound + bytes ..< leaf.source.upperBound + bytes
            } else if NSMaxRange(leaf.place) > grown.place.location {
                leaves[index].place.length += units
                let end = max(leaf.source.upperBound + bytes, leaf.source.lowerBound)
                leaves[index].source = leaf.source.lowerBound ..< end
            }
        }
    }
}
#endif
