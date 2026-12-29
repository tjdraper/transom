package textsearch

import (
	"regexp"
	"regexp/syntax"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// pattern is what's looked for.
type pattern struct {
	// plain is the whole of it, when there's no need for a regular expression.
	plain *literal
	regex *regexp.Regexp
	// needed is something every match has in it, so a file without it needn't be looked at closely. It's
	// nil when there's no such thing.
	needed     *literal
	wholeWords bool
	// asLines is whether a line ends the same way in every file. A regular expression's $ comes only
	// before a \n, and its dot would take a \r for part of the line.
	asLines bool
	groups  int
	// names are the groups', by their numbers.
	names []string
}

func patternOf(asked protocol.SearchText) (*pattern, *protocol.Error) {
	p := &pattern{wholeWords: asked.WholeWords}
	isPlain := !asked.Regex && !strings.Contains(asked.Query, "\n") && (asked.MatchCase || isASCII(asked.Query))
	if isPlain {
		plain := literalOf(asked.Query, !asked.MatchCase)
		p.plain, p.needed = &plain, &plain
		return p, nil
	}
	source := asked.Query
	if !asked.Regex {
		source = regexp.QuoteMeta(source)
	}
	flags := syntax.Perl &^ syntax.OneLine
	if !asked.MatchCase {
		flags |= syntax.FoldCase
	}
	parsed, err := syntax.Parse(source, flags)
	if err != nil {
		return nil, badPattern()
	}
	p.asLines = !strings.Contains(asked.Query, "\r") && (!asked.Regex || !strings.Contains(asked.Query, `\r`))
	p.groups, p.names = parsed.MaxCap(), parsed.CapNames()
	p.needed = neededBy(parsed)
	forgetNames(parsed)
	source = parsed.String()
	if p.wholeWords {
		// The first way finds a longer choice that ends with the word, as in "foo|foobar". The second is
		// for a match that starts or ends with something other than a letter.
		source = `(\b(?:` + source + `)\b)|(?:` + source + `)`
	}
	if p.regex, err = regexp.Compile(source); err != nil {
		return nil, badPattern()
	}
	return p, nil
}

func badPattern() *protocol.Error {
	return &protocol.Error{Code: protocol.CodeBadPattern, Message: "The pattern isn't valid."}
}

func isASCII(text string) bool {
	for i := range len(text) {
		if text[i] >= utf8.RuneSelf {
			return false
		}
	}
	return true
}

// forgetNames lets the pattern be written twice in one, where no two groups can have the same name.
func forgetNames(in *syntax.Regexp) {
	in.Name = ""
	for _, part := range in.Sub {
		forgetNames(part)
	}
}

// neededBy is the longest piece of text that every match has in it.
func neededBy(in *syntax.Regexp) *literal {
	switch in.Op {
	case syntax.OpLiteral:
		return neededIn(in.Rune, in.Flags&syntax.FoldCase != 0)
	case syntax.OpCapture, syntax.OpPlus:
		return neededBy(in.Sub[0])
	case syntax.OpRepeat:
		if in.Min > 0 {
			return neededBy(in.Sub[0])
		}
	case syntax.OpConcat:
		var longest *literal
		for _, part := range in.Sub {
			if found := neededBy(part); found != nil && (longest == nil || len(found.text) > len(longest.text)) {
				longest = found
			}
		}
		return longest
	default:
	}
	return nil
}

// neededIn leaves out line endings, which differ between files, and what has a form outside ASCII when
// case is ignored, as k has in the sign for kelvin and s in the long s.
func neededIn(letters []rune, foldsCase bool) *literal {
	longest := ""
	for part := range strings.FieldsFuncSeq(string(letters), func(r rune) bool {
		return r == '\n' || r == '\r' || (foldsCase && (r >= utf8.RuneSelf || strings.ContainsRune("kKsS", r)))
	}) {
		if len(part) > len(longest) {
			longest = part
		}
	}
	if longest == "" {
		return nil
	}
	needed := literalOf(longest, foldsCase)
	return &needed
}

// find gives the first matches in a text, at most as many as limit, each as where it and its groups
// start and end. A match is never empty.
func (p *pattern) find(text []byte, limit int) [][]int {
	if p.plain != nil {
		return p.findPlain(text, limit)
	}
	for asked := limit; ; asked *= 4 {
		found := p.regex.FindAllSubmatchIndex(text, asked)
		var kept [][]int
		for _, at := range found {
			if at[0] == at[1] || (p.wholeWords && !isWholeWords(text, at[0], at[1])) {
				continue
			}
			if kept = append(kept, p.withoutDouble(at)); len(kept) == limit {
				return kept
			}
		}
		if len(found) < asked {
			return kept
		}
	}
}

// withoutDouble gives the groups of whichever half of a pattern for whole words matched.
func (p *pattern) withoutDouble(at []int) []int {
	if !p.wholeWords {
		return at
	}
	first := 4
	if at[2] < 0 {
		first += 2 * p.groups
	}
	return append([]int{at[0], at[1]}, at[first:first+2*p.groups]...)
}

func (p *pattern) findPlain(text []byte, limit int) [][]int {
	var kept [][]int
	from := 0
	for places := p.plain.in(text); len(kept) < limit; {
		start := places.next(from)
		if start < 0 {
			break
		}
		end := start + len(p.plain.text)
		if p.wholeWords && !isWholeWords(text, start, end) {
			_, size := utf8.DecodeRune(text[start:])
			from = start + size
			continue
		}
		kept, from = append(kept, []int{start, end}), end
	}
	return kept
}

// isWholeWords reports whether neither end is in the middle of a word.
func isWholeWords(text []byte, start, end int) bool {
	before, _ := utf8.DecodeLastRune(text[:start])
	first, _ := utf8.DecodeRune(text[start:])
	last, _ := utf8.DecodeLastRune(text[:end])
	after, _ := utf8.DecodeRune(text[end:])
	return (start == 0 || !isOfWord(before) || !isOfWord(first)) && (end == len(text) || !isOfWord(last) || !isOfWord(after))
}

func isOfWord(r rune) bool {
	return r == '_' || unicode.IsLetter(r) || unicode.IsDigit(r) || unicode.IsMark(r)
}
