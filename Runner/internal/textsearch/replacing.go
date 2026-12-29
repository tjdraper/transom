package textsearch

import (
	"strconv"
	"strings"
)

// replacement is what takes a match's place.
type replacement struct {
	parts []part
}

// part is some text, or a group of the match, where 0 is all of it.
type part struct {
	text  string
	group int
}

const noGroup = -1

// replacementOf reads one. For a regular expression, $1 and ${1} are its groups, ${name} is a named one,
// \n and \t are a new line and a tab, and a backslash before $ or another backslash stands for just that.
// What means nothing stays as it is, since a $ is common in code.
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
	case 't':
		return '\t', true
	case '$', '\\':
		return text[1], true
	default:
		return 0, false
	}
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
	var filled strings.Builder
	for _, part := range r.parts {
		if part.group != noGroup {
			if start, end := match[2*part.group], match[2*part.group+1]; start >= 0 {
				filled.Write(text[start:end])
			}
			continue
		}
		if lineEnd == "\n" {
			filled.WriteString(part.text)
		} else {
			filled.WriteString(strings.ReplaceAll(strings.ReplaceAll(part.text, "\r\n", "\n"), "\n", lineEnd))
		}
	}
	return filled.String()
}
