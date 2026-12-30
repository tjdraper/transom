package client

import (
	"cmp"
	"errors"
	"slices"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/rope"
)

// piecesAtOnce is how many requests for pieces go unanswered, so that a distant runner always has one to
// answer.
const piecesAtOnce = 3

// arriving is a text that comes in pieces, either a version of the document or a conflict's other text.
type arriving struct {
	version    protocol.Version
	conflictID string
	// size is -1 until the runner has said.
	size  int64
	parts []part
	asked []*piece
	// after is the end of the last piece, which is where the next one starts.
	after int64
	// wanted is a line that someone is looking at, or -1.
	wanted int64
}

// part is some of the text that's here, with the newlines before it.
type part struct {
	start, line int64
	// startsLine is whether it's known to start where a line does.
	startsLine bool
	text       rope.Rope
}

// has reports whether the start of a line is here, and anything after it.
func (p part) has(line int64) bool {
	isLast := line == p.endLine() && p.text.LineStart(p.text.Newlines()) == p.text.Size()
	return (p.line < line || (p.line == line && p.startsLine)) && line <= p.endLine() && !isLast
}

func (p part) end() int64     { return p.start + p.text.Size() }
func (p part) endLine() int64 { return p.line + p.text.Newlines() }

// piece is a request for some of it, by the line it starts with or by its place.
type piece struct {
	start, end int64
	line       *int64
}

func newArriving(version protocol.Version, conflictID string) *arriving {
	return &arriving{version: version, conflictID: conflictID, size: -1, wanted: -1}
}

func (a *arriving) isWhole() bool {
	return a.size == 0 || (len(a.parts) == 1 && a.parts[0].start == 0 && a.parts[0].text.Size() == a.size)
}

// beginning is the text up to the first part that's missing.
func (a *arriving) beginning() rope.Rope {
	if len(a.parts) == 0 || a.parts[0].start > 0 {
		return rope.Rope{}
	}
	return a.parts[0].text
}

// add puts a piece in its place, without what's here already.
func (a *arriving) add(start, line int64, startsLine bool, text rope.Rope) {
	for i := 0; i <= len(a.parts) && text.Size() > 0; i++ {
		if i < len(a.parts) && start >= a.parts[i].end() {
			continue
		}
		fits := text.Size()
		if i < len(a.parts) {
			fits = min(fits, max(0, a.parts[i].start-start))
		}
		if fits > 0 {
			added := part{start: start, line: line, startsLine: startsLine || start == 0, text: text.Slice(0, fits)}
			a.parts = slices.Insert(a.parts, i, added)
			i++
		}
		past := fits
		if i < len(a.parts) {
			past = min(text.Size(), a.parts[i].end()-start)
		}
		line += text.Slice(0, past).Newlines()
		start, startsLine, text = start+past, false, text.Slice(past, text.Size())
	}
	joined := a.parts[:0]
	for _, next := range a.parts {
		if last := len(joined) - 1; last >= 0 && joined[last].end() == next.start {
			joined[last].text = joined[last].text.Append(next.text)
			continue
		}
		joined = append(joined, next)
	}
	a.parts = joined
}

// missing are the ranges that are neither here nor asked for.
func (a *arriving) missing() [][2]int64 {
	var taken [][2]int64
	for _, part := range a.parts {
		taken = append(taken, [2]int64{part.start, part.end()})
	}
	for _, piece := range a.asked {
		if piece.line == nil {
			taken = append(taken, [2]int64{piece.start, piece.end})
		}
	}
	slices.SortFunc(taken, func(one, other [2]int64) int { return cmp.Compare(one[0], other[0]) })
	var missing [][2]int64
	at := int64(0)
	for _, next := range append(taken, [2]int64{a.size, a.size}) {
		if next[0] > at {
			missing = append(missing, [2]int64{at, next[0]})
		}
		at = max(at, next[1])
	}
	return missing
}

// next is what to ask for now, or nil.
func (a *arriving) next() *piece {
	isWaiting := slices.ContainsFunc(a.asked, func(p *piece) bool { return p.line != nil })
	if len(a.asked) == piecesAtOnce || isWaiting || (a.size < 0 && len(a.asked) > 0) {
		return nil
	}
	if a.size < 0 {
		return a.ask(&piece{start: 0, end: pieceSize})
	}
	missing := a.missing()
	if wanted := a.lookedAt(missing); wanted != nil {
		return a.ask(wanted)
	}
	if len(missing) == 0 {
		return nil
	}
	next := missing[0]
	for _, gap := range missing {
		if gap[1] > a.after {
			next = [2]int64{max(gap[0], a.after), gap[1]}
			break
		}
	}
	end := next[0] + pieceSize
	if next[1] < a.size {
		end = min(end, next[1])
	}
	a.after = end
	return a.ask(&piece{start: next[0], end: end})
}

func (a *arriving) ask(asked *piece) *piece {
	a.asked = append(a.asked, asked)
	return asked
}

// lookedAt is the line that someone is looking at, unless it's here or on its way.
func (a *arriving) lookedAt(missing [][2]int64) *piece {
	if a.wanted < 0 {
		return nil
	}
	line := a.wanted
	from, until := int64(0), a.size
	for _, part := range a.parts {
		if part.has(line) {
			a.wanted = -1
			return nil
		}
		if part.endLine() <= line {
			from = part.end()
		} else {
			until = min(until, part.start)
		}
	}
	if from == a.size {
		a.wanted = -1
		return nil
	}
	isAsked := !slices.ContainsFunc(missing, func(gap [2]int64) bool { return gap[0] < until && gap[1] > from })
	if isAsked {
		return nil
	}
	a.wanted = -1
	return &piece{line: &line}
}

var errEmptyPiece = errors.New("a piece of a text arrived empty")

func (a *arriving) take(asked *piece, result protocol.ReadDocumentResult) error {
	a.asked = slices.DeleteFunc(a.asked, func(p *piece) bool { return p == asked })
	a.size = result.Size
	start := int64(result.Offset)
	if result.Text == "" && start < result.Size {
		return errEmptyPiece
	}
	text := rope.New(result.Text)
	a.add(start, result.Line, asked.line != nil, text)
	if asked.line != nil {
		a.after = start + text.Size()
	}
	return nil
}
