package textsearch

import (
	"bytes"
	"slices"
	"unicode/utf8"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

const (
	// lineAtMost is how much of a match's line is sent, and leadAtMost how much of it is from before the
	// match when it's cut.
	lineAtMost = 500
	leadAtMost = 100

	// replacementsAtMost is how much text a search can replace with. The app sends all of it back in one
	// message, and refuses what doesn't fit.
	replacementsAtMost = 2 << 20
)

// found is what one text has.
type found struct {
	matches []protocol.TextMatch
	// replaced is how much text the replacements come to.
	replaced int
	// isCut is whether there are more matches than were wanted.
	isCut bool
}

// look finds the matches in a text, at most as many as limit.
func (s *search) look(text []byte, limit int) found {
	original := text
	var dropped []int
	if s.pattern.asLines {
		text, dropped = withoutReturns(text)
	}
	// One more than is wanted tells whether there are more.
	places := s.pattern.find(text, limit+1)
	result := found{isCut: len(places) > limit}
	if len(places) == 0 {
		return result
	}
	lineEnd := "\n"
	if s.replacement != nil {
		lineEnd = lineEndOf(original)
	}
	at := lineReader{text: text}
	for _, place := range places[:min(len(places), limit)] {
		match := at.lineOf(place[0], place[1])
		match.Start = protocol.ByteOffset(inOriginal(dropped, place[0]))
		match.End = protocol.ByteOffset(inOriginal(dropped, place[1]))
		match.LineStart = protocol.ByteOffset(inOriginal(dropped, int(match.LineStart)))
		if s.replacement != nil {
			for i := range place {
				if place[i] >= 0 {
					place[i] = inOriginal(dropped, place[i])
				}
			}
			filled := s.replacement.fill(original, place, lineEnd)
			result.replaced += len(filled)
			if result.replaced > replacementsAtMost {
				result.isCut = true
				break
			}
			match.Replacement = &filled
		}
		result.matches = append(result.matches, match)
	}
	return result
}

// withoutReturns takes out the \r of each \r\n, and says where they were, counted in the new text.
func withoutReturns(text []byte) (without []byte, dropped []int) {
	count := bytes.Count(text, []byte("\r\n"))
	if count == 0 {
		return text, nil
	}
	without, dropped = make([]byte, 0, len(text)-count), make([]int, 0, count)
	for {
		at := bytes.Index(text, []byte("\r\n"))
		if at < 0 {
			return append(without, text...), dropped
		}
		without = append(without, text[:at]...)
		dropped = append(dropped, len(without))
		text = text[at+1:]
	}
}

// inOriginal is where a place was before the returns were taken out. Just before a new line, that's
// before its return, so the two never come apart.
func inOriginal(dropped []int, at int) int {
	before, _ := slices.BinarySearch(dropped, at)
	return at + before
}

// lineEndOf is how the text's first line ends.
func lineEndOf(text []byte) string {
	if at := bytes.IndexByte(text, '\n'); at > 0 && text[at-1] == '\r' {
		return "\r\n"
	}
	return "\n"
}

// lineReader finds the lines of matches, in order.
type lineReader struct {
	text  []byte
	line  int64
	start int
	// end is where the line ends, or -1 until it's looked for.
	end int
	// counted is how far the lines have been counted.
	counted int
}

func (l *lineReader) lineOf(start, end int) protocol.TextMatch {
	if between := l.text[l.counted:start]; l.counted == 0 || bytes.IndexByte(between, '\n') >= 0 {
		l.line += int64(bytes.Count(between, []byte("\n")))
		l.start = bytes.LastIndexByte(l.text[:start], '\n') + 1
		l.end = len(l.text)
		if at := bytes.IndexByte(l.text[start:], '\n'); at >= 0 {
			l.end = start + at
		}
		if l.end > l.start && l.end < len(l.text) && l.text[l.end-1] == '\r' {
			l.end--
		}
	}
	l.counted = start
	from, to := l.start, l.end
	if to-from > lineAtMost {
		from = max(from, start-min(leadAtMost, max(0, lineAtMost-(end-start))))
		to = min(to, from+lineAtMost)
		from = max(l.start, min(from, to-lineAtMost))
		for from < to && !utf8.RuneStart(l.text[from]) {
			from++
		}
		for to < len(l.text) && to > from && !utf8.RuneStart(l.text[to]) {
			to--
		}
	}
	return protocol.TextMatch{Line: l.line, LineStart: protocol.ByteOffset(from), Text: string(l.text[from:max(from, to)])}
}
