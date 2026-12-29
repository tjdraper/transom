package finding

import (
	"strings"
	"unicode"
	"unicode/utf8"
)

// What a match is worth. Letters that start a word, or follow the one before, say more than ones
// scattered about.
const (
	forLetter     = 16
	forFollowing  = 8
	forPartStart  = 10
	forWordStart  = 8
	forCamelStart = 7
	// firstCounts is how many times over where the first letter is counts.
	firstCounts = 2

	gapStarts = 4
	gapGrows  = 1
	// gapCosts is the least that a gap takes off, even when a part starts after it.
	gapCosts = forFollowing - (forPartStart - gapStarts)

	// impossible is low enough to stay below zero whatever is added to it.
	impossible = -1 << 20
)

// letters is which letters and digits a text has, so most names can be ruled out at a glance. All the
// other bytes share the bits that are left.
type letters uint64

func lettersOf(text string) letters {
	var found letters
	for i := range len(text) {
		found |= 1 << bitOf(text[i])
	}
	return found
}

func bitOf(b byte) uint {
	switch b = lower(b); {
	case b >= 'a' && b <= 'z':
		return uint(b - 'a')
	case b >= '0' && b <= '9':
		return uint(b-'0') + 26
	case b >= utf8.RuneSelf:
		return 63
	default:
		return uint(b)%27 + 36
	}
}

// Every name in the project goes through these for each letter typed, and a table is several times as
// fast as comparing.
var lowers, kinds = tables()

type kind uint8

const (
	mark kind = iota
	slash
	lowerCase
	upperCase
	digit
)

func tables() (lowers [256]byte, kinds [256]kind) {
	for i := range lowers {
		b := byte(i)
		lowers[i] = b
		switch {
		case b >= 'A' && b <= 'Z':
			lowers[i], kinds[i] = b+'a'-'A', upperCase
		case b >= '0' && b <= '9':
			kinds[i] = digit
		case b == '/':
			kinds[i] = slash
		case (b >= 'a' && b <= 'z') || b >= utf8.RuneSelf:
			kinds[i] = lowerCase
		}
	}
	return lowers, kinds
}

func lower(b byte) byte { return lowers[b] }

// bonuses are for a letter of the second kind that comes after one of the first.
var bonuses = func() (bonuses [digit + 1][digit + 1]int32) {
	for before := range bonuses {
		for now := range bonuses[before] {
			switch before, now := kind(before), kind(now); {
			case before == slash:
				bonuses[before][now] = forPartStart
			case before == mark && now > slash:
				bonuses[before][now] = forWordStart
			case (now == upperCase || now == digit) && now != before:
				bonuses[before][now] = forCamelStart
			}
		}
	}
	return bonuses
}()

// term is one part of what's looked for, in lower case.
type term struct {
	text    string
	letters letters
	// others are its letters outside ASCII. They're compared as whole letters, not as bytes.
	others []rune
	// isPath is whether it has a slash, so it's about more than the name.
	isPath bool
}

func termsOf(query string) []term {
	var terms []term
	for text := range strings.FieldsSeq(query) {
		next := term{letters: lettersOf(text), isPath: strings.Contains(text, "/")}
		var plain strings.Builder
		for _, r := range text {
			r = unicode.ToLower(r)
			if r >= utf8.RuneSelf {
				r = next.codeOf(r, true)
			}
			plain.WriteByte(byte(r)) //nolint:gosec // G115: a code is one byte.
		}
		next.text = plain.String()
		terms = append(terms, next)
	}
	return terms
}

// mostInPath is the most a term can score, besides what its place in the name gives. That's with its
// letters all together, at the start of a part of the path.
func (t *term) mostInPath() int {
	first, following := forLetter+firstCounts*forPartStart, len(t.text)-1
	return first + (forLetter+forFollowing)*following + (forPartStart-forFollowing)*strings.Count(t.text[:following], "/")
}

// isTogether reports whether a term's letters are all together somewhere in text. It can be wrong only by
// saying so.
func isTogether(t *term, text []byte) bool {
	if len(t.others) > 0 {
		return true
	}
	first := t.text[0]
	for at := 0; at+len(t.text) <= len(text); at++ {
		if lowers[text[at]] != first {
			continue
		}
		i := 1
		for i < len(t.text) && lowers[text[at+i]] == t.text[i] {
			i++
		}
		if i == len(t.text) {
			return true
		}
	}
	return false
}

const unknownLetter = 0xFF

// codeOf gives a letter outside ASCII a byte that stands for it in this term.
func (t *term) codeOf(r rune, isNew bool) rune {
	code := rune(utf8.RuneSelf)
	for _, known := range t.others {
		if known == r {
			return code
		}
		code++
	}
	if !isNew || code == unknownLetter {
		return unknownLetter
	}
	t.others = append(t.others, r)
	return code
}

// matcher has room to compare in, which is used again for each name.
type matcher struct {
	first []int
	// ending is the best with a letter matched at each place, and open the best with it matched
	// earlier. Each has a row for each letter of the term.
	ending []int32
	open   []int32
	bonus  []int32
}

// coded gives text a byte for each of its letters. offsets is where each starts, or nil when they're
// the bytes themselves.
func (m *matcher) coded(t *term, text []byte) (coded []byte, offsets []int) {
	if len(t.others) == 0 {
		return text, nil
	}
	for i := 0; i < len(text); {
		r, size := utf8.DecodeRune(text[i:])
		if r >= utf8.RuneSelf {
			r = t.codeOf(unicode.ToLower(r), false)
		}
		coded, offsets = append(coded, byte(r)), append(offsets, i) //nolint:gosec // G115: the same.
		i += size
	}
	return coded, offsets
}

// score is how well a term matches a text, whose letters have to be in the term's order. places gets
// where each is, when it's wanted.
func (m *matcher) score(t *term, text []byte, places *[]int) (score int, isMatch bool) {
	text, offsets := m.coded(t, text)
	if !m.findFirst(t.text, text) {
		return 0, false
	}
	width, count := len(text), len(t.text)
	m.makeRoom(width, count)
	bonusesOf(text, m.bonus)
	for row := range count {
		ending, open := m.ending[row*width:(row+1)*width], m.open[row*width:(row+1)*width]
		letter, start := t.text[row], m.first[row]
		best := int32(impossible)
		bonus := m.bonus[:width]
		if row == 0 {
			for at := start; at < width; at++ {
				open[at], ending[at] = best, impossible
				if lowers[text[at]] == letter {
					ending[at] = forLetter + firstCounts*bonus[at]
				}
				best = max(best-gapGrows, ending[at]-gapStarts)
			}
			continue
		}
		endingAbove, openAbove := m.ending[(row-1)*width:row*width], m.open[(row-1)*width:row*width]
		for at := start; at < width; at++ {
			open[at], ending[at] = best, impossible
			if lowers[text[at]] == letter {
				ending[at] = forLetter + max(endingAbove[at-1]+max(bonus[at], forFollowing), openAbove[at-1]+bonus[at])
			}
			best = max(best-gapGrows, ending[at]-gapStarts)
		}
	}
	last := m.ending[(count-1)*width : count*width]
	end, best := 0, int32(impossible)
	for at := m.first[count-1]; at < width; at++ {
		if last[at] > best {
			end, best = at, last[at]
		}
	}
	if places != nil {
		m.trace(end, width, count, func(at int) {
			if offsets != nil {
				at = offsets[at]
			}
			*places = append(*places, at)
		})
	}
	return int(best), best > 0
}

// findFirst finds the earliest each letter can be, and reports false when they aren't all there.
func (m *matcher) findFirst(letters string, text []byte) bool {
	m.first = m.first[:0]
	at := 0
	for i := range len(letters) {
		for at < len(text) && lowers[text[at]] != letters[i] {
			at++
		}
		if at == len(text) {
			return false
		}
		m.first = append(m.first, at)
		at++
	}
	return len(letters) > 0
}

func (m *matcher) makeRoom(width, count int) {
	if size := width * count; len(m.ending) < size {
		m.ending, m.open = make([]int32, 2*size), make([]int32, 2*size)
	}
	if len(m.bonus) < width {
		m.bonus = make([]int32, 2*width)
	}
}

func bonusesOf(text []byte, found []int32) {
	before := slash
	found = found[:len(text)]
	for at, b := range text {
		now := kinds[b]
		found[at], before = bonuses[before][now], now
	}
}

// trace goes back over the best match, from its last letter.
func (m *matcher) trace(end, width, count int, tell func(at int)) {
	at := end
	for row := count - 1; ; row-- {
		tell(at)
		if row == 0 {
			return
		}
		value := m.ending[row*width+at] - forLetter
		ending, open := m.ending[(row-1)*width:row*width], m.open[(row-1)*width:row*width]
		at--
		if ending[at]+max(m.bonus[at+1], forFollowing) == value {
			continue
		}
		// It's as many places back as the gap has taken off.
		left := open[at]
		for at--; ending[at]-gapStarts != left; at-- {
			left += gapGrows
		}
	}
}
