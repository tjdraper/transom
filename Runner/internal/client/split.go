package client

import (
	"unicode/utf8"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

const (
	// Leaves room for the rest of the message.
	editWeightLimit = protocol.MaxMessageSize - 1<<20
	changeWeight    = 96
	// JSON can write one byte as six, such as \u0000.
	byteWeight = 6
)

// splitChanges cuts off as many changes as one message holds. The rest are made to the text that
// the first ones make.
func splitChanges(changes []protocol.Change, limit int) (first, rest []protocol.Change) {
	room := limit
	shift := protocol.ByteOffset(0)
	for i, change := range changes {
		fits := (room - changeWeight) / byteWeight
		if len(change.Text) <= fits {
			first = append(first, change)
			room -= changeWeight + len(change.Text)*byteWeight
			shift += protocol.ByteOffset(len(change.Text)) - (change.End - change.Start)
			continue
		}
		end := max(fits, 0)
		for end > 0 && !utf8.RuneStart(change.Text[end]) {
			end--
		}
		if end > 0 {
			first = append(first, protocol.Change{Start: change.Start, End: change.End, Text: change.Text[:end]})
			start := change.Start + shift + protocol.ByteOffset(end)
			rest = append(rest, protocol.Change{Start: start, End: start, Text: change.Text[end:]})
			shift += protocol.ByteOffset(end) - (change.End - change.Start)
			i++
		}
		for _, later := range changes[i:] {
			rest = append(rest, protocol.Change{Start: later.Start + shift, End: later.End + shift, Text: later.Text})
		}
		return first, rest
	}
	return first, nil
}
