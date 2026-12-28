package protocol

import (
	"errors"
	"slices"
	"strings"
	"unicode/utf8"
)

// ByteOffset counts bytes of UTF-8 from the start of a document's text.
type ByteOffset int64

// Change replaces the bytes from Start up to End.
type Change struct {
	Start ByteOffset `json:"start"`
	End   ByteOffset `json:"end"`
	Text  string     `json:"text"`
}

// ErrBadChanges is returned for changes that don't fit the text they're made to.
var ErrBadChanges = errors.New("the changes don't fit the text")

// Apply makes changes to text. All of them count in the text before any is made.
func Apply(text string, changes []Change) (string, error) {
	var result strings.Builder
	position := ByteOffset(0)
	for _, change := range changes {
		if change.Start < position || change.End < change.Start || change.End > ByteOffset(len(text)) ||
			!isBoundary(text, change.Start) || !isBoundary(text, change.End) || !utf8.ValidString(change.Text) {
			return "", ErrBadChanges
		}
		result.WriteString(text[position:change.Start])
		result.WriteString(change.Text)
		position = change.End
	}
	result.WriteString(text[position:])
	return result.String(), nil
}

func isBoundary(text string, offset ByteOffset) bool {
	return offset == ByteOffset(len(text)) || utf8.RuneStart(text[offset])
}

// Compose joins two lists of changes into one that does the same, where next counts in the text
// that first makes.
func Compose(first, next []Change) []Change {
	composed := slices.Clone(first)
	// From the last, so the offsets of the ones still to come stay right.
	for _, change := range slices.Backward(next) {
		composed = composeOne(composed, change)
	}
	return composed
}

func composeOne(changes []Change, next Change) []Change {
	var before, after []Change
	merged := next
	shift := ByteOffset(0)
	touched := false
	for _, change := range changes {
		start := change.Start + shift
		end := start + ByteOffset(len(change.Text))
		grown := shift + ByteOffset(len(change.Text)) - (change.End - change.Start)
		switch {
		case end < next.Start:
			before = append(before, change)
		case start > next.End:
			after = append(after, change)
			continue
		default:
			if !touched {
				touched = true
				merged.Start = min(next.Start-shift, change.Start)
				if next.Start > start {
					merged.Text = change.Text[:next.Start-start] + merged.Text
				}
			}
			if next.End < end {
				merged.Text += change.Text[next.End-start:]
			}
			// Counted in the first text, with what `next` covers past the end of this change.
			merged.End = change.End + max(0, next.End-end)
		}
		shift = grown
	}
	if !touched {
		merged.Start -= shift
		merged.End -= shift
	}
	if merged.Start != merged.End || merged.Text != "" {
		before = append(before, merged)
	}
	return append(before, after...)
}
