package textsearch

import (
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"
)

// replacement is what takes a match's place.
type replacement struct {
	parts []part
}

// part is some text, or a group of the match, where 0 is all of it, or a letter that changes the case of what
// comes after it.
type part struct {
	text   string
	group  int
	casing byte
}

const noGroup = -1

// replacementOf reads one. For a regular expression, $1 and ${1} are its groups, ${name} is a named one,
// \n, \r, and \t are a new line, a return, and a tab, and a backslash before $ or another backslash stands for
// just that. \U and \L change the case up to a \E, and \u and \l that of one letter. What means nothing stays as
// it is, since a $ is common in code. The core's replacing in one file goes by the same rules.
func replacementOf(text string, p *pattern, isRegex bool) replacement {
	if !isRegex {
		return replacement{parts: []part{{text: text, group: noGroup}}}
	}
	var r replacement
	var plain strings.Builder
	for i := 0; i < len(text); {
		if group, size := groupAt(text[i:], p.groups, p.names); size > 0 {
			r.parts = append(r.parts, part{text: plain.String(), group: noGroup}, part{group: group})
			plain.Reset()
			i += size
			continue
		}
		if escaped, ok := escapeAt(text[i:]); ok {
			plain.WriteByte(escaped)
			i += 2
			continue
		}
		if casing, ok := casingAt(text[i:]); ok {
			r.parts = append(r.parts, part{text: plain.String(), group: noGroup}, part{group: noGroup, casing: casing})
			plain.Reset()
			i += 2
			continue
		}
		plain.WriteByte(text[i])
		i++
	}
	r.parts = append(r.parts, part{text: plain.String(), group: noGroup})
	return r
}

func escapeAt(text string) (byte, bool) {
	if len(text) < 2 || text[0] != '\\' {
		return 0, false
	}
	switch text[1] {
	case 'n':
		return '\n', true
	case 'r':
		return '\r', true
	case 't':
		return '\t', true
	case '$', '\\':
		return text[1], true
	default:
		return 0, false
	}
}

func casingAt(text string) (byte, bool) {
	if len(text) < 2 || text[0] != '\\' || !strings.ContainsRune("ULEul", rune(text[1])) {
		return 0, false
	}
	return text[1], true
}

// groupAt reads a group at the start of text, and gives a size of 0 when there's none. As many digits
// count as make a group that exists.
func groupAt(text string, groups int, names []string) (group, size int) {
	if len(text) < 2 || text[0] != '$' {
		return 0, 0
	}
	if name, _, isClosed := strings.Cut(text[1:], "}"); isClosed && strings.HasPrefix(name, "{") {
		name = name[1:]
		size = len(name) + 3
		for i, known := range names {
			if known == name && name != "" {
				return i, size
			}
		}
		if number, err := strconv.ParseUint(name, 10, 16); err == nil && int(number) <= groups {
			return int(number), size
		}
		return 0, 0
	}
	for end := 2; end <= len(text) && text[end-1] >= '0' && text[end-1] <= '9'; end++ {
		number, err := strconv.ParseUint(text[1:end], 10, 16)
		if err != nil || int(number) > groups {
			break
		}
		group, size = int(number), end
	}
	return group, size
}

// fill makes the replacement for a match in text, whose lines end as given.
func (r replacement) fill(text []byte, match []int, lineEnd string) string {
	var filled casedText
	for _, part := range r.parts {
		switch {
		case part.casing != 0:
			filled.take(part.casing)
		case part.group != noGroup:
			if start, end := match[2*part.group], match[2*part.group+1]; start >= 0 {
				filled.add(string(text[start:end]))
			}
		case lineEnd == "\n":
			filled.add(part.text)
		default:
			filled.add(strings.ReplaceAll(strings.ReplaceAll(part.text, "\r\n", "\n"), "\n", lineEnd))
		}
	}
	return filled.text.String()
}

// casedText changes the case of what's added, as the letters it has taken ask.
type casedText struct {
	text strings.Builder
	// all is for everything up to a \E, and next for one letter. 0 leaves the case alone.
	all, next byte
}

func (c *casedText) take(letter byte) {
	switch letter {
	case 'E':
		c.all = 0
	case 'u', 'l':
		c.next = letter
	default:
		c.all = letter
	}
}

func (c *casedText) add(text string) {
	if c.next != 0 && text != "" {
		_, size := utf8.DecodeRuneInString(text)
		c.text.WriteString(cased(text[:size], c.next))
		text, c.next = text[size:], 0
	}
	c.text.WriteString(cased(text, c.all))
}

func cased(text string, letter byte) string {
	switch letter {
	case 'U', 'u':
		return strings.Map(unicode.ToUpper, text)
	case 'L', 'l':
		return strings.Map(unicode.ToLower, text)
	default:
		return text
	}
}
