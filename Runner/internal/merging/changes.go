package merging

import (
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/rope"
)

// Changes turn one text into another. Each covers as little as it can of the lines that differ, so a
// cursor beside one stays where it was.
func Changes(from, to rope.Rope) []protocol.Change {
	before, after := lines{from}, lines{to}
	changes := []protocol.Change{}
	for _, found := range joinTouching(compare(before, after), func(hunk) bool { return true }) {
		old, text := before.between(found.fromStart, found.fromEnd), after.between(found.toStart, found.toEnd)
		start := rope.SameStart(old, text)
		for !old.IsBoundary(start) || !text.IsBoundary(start) {
			start--
		}
		old, text = old.Slice(start, old.Size()), text.Slice(start, text.Size())
		end := rope.SameEnd(old, text)
		for !old.IsBoundary(old.Size() - end) {
			end--
		}
		offset := before.offset(found.fromStart) + protocol.ByteOffset(start)
		changes = append(changes, protocol.Change{
			Start: offset, End: offset + protocol.ByteOffset(old.Size()-end), Text: text.Slice(0, text.Size()-end).String(),
		})
	}
	return changes
}

// Unchanged finds where the lines from start to end of a text are in the one it was made from. It
// reports false when any of them was changed since, or when lines were added or deleted among them.
func Unchanged(from, to rope.Rope, start, end protocol.ByteOffset) (fromStart, fromEnd protocol.ByteOffset, ok bool) {
	before, after := lines{from}, lines{to}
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
