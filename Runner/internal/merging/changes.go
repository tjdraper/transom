package merging

import (
	"unicode/utf8"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// Changes turn one text into another. Each covers as little as it can of the lines that differ, so a
// cursor beside one stays where it was.
func Changes(from, to string) []protocol.Change {
	if from == to {
		return []protocol.Change{}
	}
	before, after := linesOf(from), linesOf(to)
	changes := []protocol.Change{}
	for _, found := range compare(before, after) {
		old, text := before.between(found.fromStart, found.fromEnd), after.between(found.toStart, found.toEnd)
		start := sameStart(old, text)
		end := sameEnd(old[start:], text[start:])
		offset := before.offset(found.fromStart)
		changes = append(changes, protocol.Change{
			Start: offset + protocol.ByteOffset(start), End: offset + protocol.ByteOffset(len(old)-end), Text: text[start : len(text)-end],
		})
	}
	return changes
}

func sameStart(one, other string) int {
	same := 0
	for same < len(one) && same < len(other) && one[same] == other[same] {
		same++
	}
	for same > 0 && (!isBoundary(one, same) || !isBoundary(other, same)) {
		same--
	}
	return same
}

func sameEnd(one, other string) int {
	same := 0
	for same < len(one) && same < len(other) && one[len(one)-1-same] == other[len(other)-1-same] {
		same++
	}
	for same > 0 && !utf8.RuneStart(one[len(one)-same]) {
		same--
	}
	return same
}

func isBoundary(text string, at int) bool {
	return at == len(text) || utf8.RuneStart(text[at])
}

// Unchanged finds where the lines from start to end of a text are in the one it was made from. It
// reports false when any of them was changed since, or when lines were added or deleted among them.
func Unchanged(from, to string, start, end protocol.ByteOffset) (fromStart, fromEnd protocol.ByteOffset, ok bool) {
	before, after := linesOf(from), linesOf(to)
	first, last := after.at(start), after.at(end)
	moved := 0
	for _, found := range compare(before, after) {
		switch {
		case found.toEnd < first, found.toEnd == first && first < last:
			moved = found.fromEnd - found.toEnd
		case found.toStart > last, found.toStart == last && first < last:
			return before.offset(first + moved), before.offset(last + moved), true
		default:
			return 0, 0, false
		}
	}
	return before.offset(first + moved), before.offset(last + moved), true
}
