package textsearch

import (
	"bytes"
	"strings"
)

// literal finds one piece of text quickly. Go's own way of ignoring case looks at every byte, and this
// one lets the processor skip to a letter that's rarely used.
type literal struct {
	text string
	// foldsCase is only for ASCII, and text is in lower case then.
	foldsCase bool
	rare      int
}

// commonest are the bytes that code is mostly made of, the commonest first. Any other is rarer.
const commonest = " etaoirnslcdupmhgfb_.,()\"';:$->/=wyvk0x1*{}[]<z2jq"

func literalOf(text string, foldsCase bool) literal {
	l := literal{text: text, foldsCase: foldsCase}
	if foldsCase {
		l.text = strings.ToLower(text)
	}
	rarest := -1
	for i := range len(l.text) {
		rank := strings.IndexByte(commonest, l.text[i])
		if rank < 0 {
			rank = len(commonest)
		}
		if rank > rarest {
			l.rare, rarest = i, rank
		}
	}
	return l
}

// finder goes through one text.
type finder struct {
	literal

	text []byte
	// nextLower and nextUpper are where the rare letter is next, in each case.
	nextLower int
	nextUpper int
}

func (l literal) in(text []byte) *finder {
	return &finder{literal: l, text: text, nextLower: -1, nextUpper: -1}
}

// next is where the literal is at from or after it, or -1. from never goes back.
func (f *finder) next(from int) int {
	if !f.foldsCase {
		at := bytes.Index(f.text[from:], []byte(f.literal.text))
		if at < 0 {
			return -1
		}
		return from + at
	}
	lower := f.literal.text[f.rare]
	upper := lower
	if lower >= 'a' && lower <= 'z' {
		upper -= 'a' - 'A'
	}
	for {
		place := from + f.rare
		if place >= len(f.text) {
			return -1
		}
		f.nextLower = f.seek(lower, place, f.nextLower)
		found := f.nextLower
		if upper != lower {
			f.nextUpper = f.seek(upper, place, f.nextUpper)
			found = min(found, f.nextUpper)
		}
		if found == len(f.text) {
			return -1
		}
		start := found - f.rare
		if start+len(f.literal.text) <= len(f.text) && isSame(f.text[start:], f.literal.text) {
			return start
		}
		from = start + 1
	}
}

func (f *finder) seek(b byte, from, known int) int {
	if known >= from {
		return known
	}
	at := bytes.IndexByte(f.text[from:], b)
	if at < 0 {
		return len(f.text)
	}
	return from + at
}

func isSame(text []byte, lower string) bool {
	for i := range len(lower) {
		b := text[i]
		if b >= 'A' && b <= 'Z' {
			b += 'a' - 'A'
		}
		if b != lower[i] {
			return false
		}
	}
	return true
}
