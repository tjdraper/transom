// Package gitpatterns matches paths the way .gitignore and .gitattributes do.
package gitpatterns

import (
	"bytes"
	"strings"
)

// Pattern is one pattern from a .gitignore or a .gitattributes.
type Pattern struct {
	text string
	// Negated patterns bring back what an earlier one left out.
	Negated bool
	// FoldersOnly patterns ended with a slash.
	FoldersOnly bool
	// anywhere patterns have no slash inside them, and match a name at any depth.
	anywhere bool
	literal  bool
	foldCase bool
}

// Parse reads a pattern. Its text must not be empty.
func Parse(text string, foldCase bool) Pattern {
	pattern := Pattern{foldCase: foldCase}
	if rest, found := strings.CutPrefix(text, "!"); found {
		pattern.Negated = true
		text = rest
	}
	if rest, found := strings.CutSuffix(text, "/"); found {
		pattern.FoldersOnly = true
		text = rest
	}
	pattern.anywhere = !strings.Contains(text, "/")
	text = strings.TrimPrefix(text, "/")
	if foldCase {
		text = lower(text)
	}
	pattern.text = text
	pattern.literal = !strings.ContainsAny(text, `*?[\`)
	return pattern
}

// Matches reports whether the pattern matches a path, given relative to the folder its file is in.
func (p Pattern) Matches(path string, isFolder bool) bool {
	if p.FoldersOnly && !isFolder {
		return false
	}
	if p.anywhere {
		path = path[strings.LastIndexByte(path, '/')+1:]
	}
	if p.foldCase {
		path = lower(path)
	}
	if p.literal {
		return p.text == path
	}
	return match(p.text, path) == matched
}

// lower folds only ASCII, as Git does.
func lower(text string) string {
	for i := range len(text) {
		if text[i] >= 'A' && text[i] <= 'Z' {
			return string(bytes.Map(func(r rune) rune {
				if r >= 'A' && r <= 'Z' {
					return r + 'a' - 'A'
				}
				return r
			}, []byte(text)))
		}
	}
	return text
}

type verdict int

const (
	matched verdict = iota
	unmatched
	// Without these two, a pattern with many stars takes exponential time to fail.
	noMatchPossible
	noMatchBeforeSlash
)

// match follows Git's wildmatch.c, with its WM_PATHNAME flag, so the two agree on odd patterns.
func match(pattern, text string) verdict {
	p, t := 0, 0
	for ; p < len(pattern); p, t = p+1, t+1 {
		c := pattern[p]
		if t >= len(text) && c != '*' {
			return noMatchPossible
		}
		switch c {
		case '\\':
			p++
			if p >= len(pattern) || text[t] != pattern[p] {
				return unmatched
			}
		case '?':
			if text[t] == '/' {
				return unmatched
			}
		case '*':
			return matchStar(pattern, p, text[t:])
		case '[':
			next, found := matchClass(pattern, p, text[t])
			if next < 0 {
				return noMatchPossible
			}
			if !found || text[t] == '/' {
				return unmatched
			}
			p = next
		default:
			if text[t] != c {
				return unmatched
			}
		}
	}
	if t < len(text) {
		return unmatched
	}
	return matched
}

func matchStar(pattern string, star int, text string) verdict {
	p := star + 1
	crossesSlashes := false
	if p < len(pattern) && pattern[p] == '*' {
		for p < len(pattern) && pattern[p] == '*' {
			p++
		}
		startsPart := star == 0 || pattern[star-1] == '/'
		endsPart := p == len(pattern) || pattern[p] == '/' || strings.HasPrefix(pattern[p:], `\/`)
		if startsPart && endsPart {
			// "**/" also matches no folders at all.
			if p < len(pattern) && pattern[p] == '/' && match(pattern[p+1:], text) == matched {
				return matched
			}
			crossesSlashes = true
		}
	}
	rest := pattern[p:]
	if rest == "" {
		if !crossesSlashes && strings.Contains(text, "/") {
			return noMatchBeforeSlash
		}
		return matched
	}
	if !crossesSlashes && rest[0] == '/' {
		slash := strings.IndexByte(text, '/')
		if slash < 0 {
			return noMatchPossible
		}
		return match(rest, text[slash:])
	}
	for t := 0; t < len(text); t++ {
		switch result := match(rest, text[t:]); {
		case result == matched, result == noMatchPossible, result == noMatchBeforeSlash && !crossesSlashes:
			return result
		}
		if !crossesSlashes && text[t] == '/' {
			return noMatchBeforeSlash
		}
	}
	return noMatchPossible
}

// matchClass matches one byte against the class that starts at open, and says where it ends, or -1
// when it never does.
func matchClass(pattern string, open int, b byte) (end int, found bool) {
	p := open + 1
	negated := p < len(pattern) && (pattern[p] == '!' || pattern[p] == '^')
	if negated {
		p++
	}
	previous := byte(0)
	for first := true; ; first = false {
		if p >= len(pattern) {
			return -1, false
		}
		c := pattern[p]
		switch {
		case c == ']' && !first:
			return p, found != negated
		case c == '-' && previous != 0 && p+1 < len(pattern) && pattern[p+1] != ']':
			p++
			last := pattern[p]
			if last == '\\' {
				p++
				if p >= len(pattern) {
					return -1, false
				}
				last = pattern[p]
			}
			found = found || (previous <= b && b <= last)
			// A range can't start where another ended.
			previous = 0
		case c == '[' && p+1 < len(pattern) && pattern[p+1] == ':':
			length := strings.IndexByte(pattern[p+2:], ']')
			if length < 0 {
				return -1, false
			}
			name, isNamed := strings.CutSuffix(pattern[p+2:p+2+length], ":")
			if !isNamed {
				// It only looked like a named class, so this is an ordinary bracket.
				found = found || b == '['
				previous = '['
				break
			}
			isIn, known := classes[name]
			if !known {
				return -1, false
			}
			found = found || isIn(b)
			p += 2 + length
			previous = 0
		default:
			if c == '\\' {
				p++
				if p >= len(pattern) {
					return -1, false
				}
				c = pattern[p]
			}
			found = found || b == c
			previous = c
		}
		p++
	}
}

func isDigit(b byte) bool { return b >= '0' && b <= '9' }
func isLower(b byte) bool { return b >= 'a' && b <= 'z' }
func isUpper(b byte) bool { return b >= 'A' && b <= 'Z' }
func isAlpha(b byte) bool { return isLower(b) || isUpper(b) }
func isGraph(b byte) bool { return b > ' ' && b < 0x7F }

var classes = map[string]func(byte) bool{
	"alnum":  func(b byte) bool { return isAlpha(b) || isDigit(b) },
	"alpha":  isAlpha,
	"blank":  func(b byte) bool { return b == ' ' || b == '\t' },
	"cntrl":  func(b byte) bool { return b < ' ' || b == 0x7F },
	"digit":  isDigit,
	"graph":  isGraph,
	"lower":  isLower,
	"print":  func(b byte) bool { return b == ' ' || isGraph(b) },
	"punct":  func(b byte) bool { return isGraph(b) && !isAlpha(b) && !isDigit(b) },
	"space":  func(b byte) bool { return b == ' ' || (b >= '\t' && b <= '\r') },
	"upper":  isUpper,
	"xdigit": func(b byte) bool { return isDigit(b) || (b >= 'a' && b <= 'f') || (b >= 'A' && b <= 'F') },
}
