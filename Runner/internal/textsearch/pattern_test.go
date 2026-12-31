package textsearch

import (
	"bytes"
	"math/rand/v2"
	"slices"
	"strings"
	"testing"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/rope"
)

// marked puts each match in a text between brackets, or its replacement in its place.
func marked(t *testing.T, text string, asked protocol.SearchText) string {
	t.Helper()
	p, refusal := patternOf(asked)
	if refusal != nil {
		t.Fatal(refusal)
	}
	s := &search{reader: reader{pattern: p}}
	if asked.Replacement != nil {
		r := replacementOf(*asked.Replacement, p, asked.Regex)
		s.replacement = &r
	}
	var changes []protocol.Change
	for _, match := range s.look([]byte(text), 1000).matches {
		change := protocol.Change{Start: match.Start, End: match.End, Text: "[" + text[match.Start:match.End] + "]"}
		if match.Replacement != nil {
			change.Text = *match.Replacement
		}
		changes = append(changes, change)
	}
	result, err := protocol.Apply(rope.New(text), changes)
	if err != nil {
		t.Fatal(err)
	}
	return result.String()
}

func TestWhatMatches(t *testing.T) {
	tests := map[string]struct {
		asked protocol.SearchText
		text  string
		want  string
	}{
		"either case":            {protocol.SearchText{Query: "cart"}, "Cart CART scart", "[Cart] [CART] s[cart]"},
		"one case":               {protocol.SearchText{Query: "cart", MatchCase: true}, "Cart cart", "Cart [cart]"},
		"characters of patterns": {protocol.SearchText{Query: "a.b("}, "a.b( axb(", "[a.b(] axb("},
		"either case, accented":  {protocol.SearchText{Query: "É"}, "é É e", "[é] [É] e"},
		"several lines":          {protocol.SearchText{Query: "a\nb"}, "a\nb a\r\nb", "[a\nb] [a\r\nb]"},
		"a return of its own":    {protocol.SearchText{Query: "a\r\nb"}, "a\nb a\r\nb", "a\nb [a\r\nb]"},
		"one after another":      {protocol.SearchText{Query: "aa"}, "aaaaa", "[aa][aa]a"},

		"whole words": {
			protocol.SearchText{Query: "cat", WholeWords: true}, "cat cats scat cat_ caté $cat cat", "[cat] cats scat cat_ caté $[cat] [cat]",
		},
		"whole words, starting with a sign": {protocol.SearchText{Query: "$cat", WholeWords: true}, "a$cat $cats", "a[$cat] $cats"},
		"whole words of a pattern": {
			protocol.SearchText{Query: `cat|cats|\$x`, WholeWords: true, Regex: true}, "cats catsy $x $xy", "[cats] catsy [$x] $xy",
		},

		"a pattern":                {protocol.SearchText{Query: `c\w+t`, Regex: true}, "cart CART", "[cart] [CART]"},
		"a pattern in one case":    {protocol.SearchText{Query: `c\w+t`, Regex: true, MatchCase: true}, "cart CART", "[cart] CART"},
		"each line's ends":         {protocol.SearchText{Query: `^a|a$`, Regex: true}, "aba\naba", "[a]b[a]\n[a]b[a]"},
		"ends before a return":     {protocol.SearchText{Query: `a$`, Regex: true}, "ba\r\nba\r\n", "b[a]\r\nb[a]\r\n"},
		"no return in the line":    {protocol.SearchText{Query: `a.*`, Regex: true}, "ab\r\nc", "[ab]\r\nc"},
		"both halves of an ending": {protocol.SearchText{Query: `b\n`, Regex: true}, "ab\r\nc", "a[b\r\n]c"},
		"nothing that's empty":     {protocol.SearchText{Query: `a*`, Regex: true}, "baab", "b[aa]b"},
		"the sign for kelvin":      {protocol.SearchText{Query: `\bk+\b`, Regex: true}, "K \u212A", "[K] \u212A"},
		"the same letter twice":    {protocol.SearchText{Query: `k{2}x`, Regex: true}, "\u212Akx", "[\u212Akx]"},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			// Act
			got := marked(t, test.text, test.asked)

			// Assert
			if got != test.want {
				t.Errorf("got %q, want %q", got, test.want)
			}
		})
	}
}

func TestWhatAMatchBecomes(t *testing.T) {
	tests := map[string]struct {
		query, replacement string
		isPlain, isWhole   bool
		text, want         string
	}{
		"text as it is":              {query: "a", replacement: `$1\n`, isPlain: true, text: "a", want: `$1\n`},
		"groups":                     {query: `(\w+) (\w+)`, replacement: "$2 ${1}x $0", text: "a b", want: "b ax a b"},
		"a digit after a group":      {query: `(a)`, replacement: "$10", text: "a", want: "a0"},
		"a named group":              {query: `(?P<first>a)(b)`, replacement: "${first}$2", text: "ab", want: "ab"},
		"groups of whole words":      {query: `(a)(\w)|(\$)(b)`, replacement: "<$1$2$3$4>", isWhole: true, text: "ac $b", want: "<ac> <$b>"},
		"a group with nothing":       {query: `a(b)?`, replacement: "<$1>", text: "a", want: "<>"},
		"signs that mean nothing":    {query: `a`, replacement: `$total $9 ${x} \App \\ \$1`, text: "a", want: `$total $9 ${x} \App \ $1`},
		"cases":                      {query: `(\w+) (\w+)`, replacement: `\u$1 \U$2é\E x\l\U$2\E`, text: "one two", want: "One TWOÉ xtWO"},
		"a case for what's next":     {query: `(x)?(\w+)`, replacement: `\u$1$2`, text: "one", want: "One"},
		"new lines and tabs":         {query: `a`, replacement: `b\n\tc`, text: "a\n", want: "b\n\tc\n"},
		"the file's own endings":     {query: `a`, replacement: `b\nc`, text: "a\r\n", want: "b\r\nc\r\n"},
		"the same, for text":         {query: "a", replacement: "b\nc", isPlain: true, text: "a\r\n", want: "b\r\nc\r\n"},
		"what it matched, unchanged": {query: `(?s)a(.*)d`, replacement: "$1", text: "a\r\nb\nc\r\nd", want: "\r\nb\nc\r\n"},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			// Act
			got := marked(t, test.text, protocol.SearchText{
				Query: test.query, Regex: !test.isPlain, WholeWords: test.isWhole, Replacement: &test.replacement,
			})

			// Assert
			if got != test.want {
				t.Errorf("got %q, want %q", got, test.want)
			}
		})
	}
}

func TestABadPatternIsRefused(t *testing.T) {
	for _, query := range []string{"(", "a)(b", `\1`, "[z-a]", "a{2,1}"} {
		// Act
		_, refusal := patternOf(protocol.SearchText{Query: query, Regex: true, WholeWords: true})

		// Assert
		if refusal == nil || refusal.Code != protocol.CodeBadPattern {
			t.Errorf("%q got %v", query, refusal)
		}
	}
}

func TestAMatchIsShownInItsLine(t *testing.T) {
	long := strings.Repeat("é", 1000)
	tests := map[string]struct {
		text string
		want protocol.TextMatch
	}{
		"the first line": {"a x b\nc", protocol.TextMatch{Start: 2, End: 3, Line: 0, LineStart: 0, Text: "a x b"}},
		"a later one":    {"a\r\n\r\n  x\r\nc", protocol.TextMatch{Start: 7, End: 8, Line: 2, LineStart: 5, Text: "  x"}},
		"the last":       {"a\nx", protocol.TextMatch{Start: 2, End: 3, Line: 1, LineStart: 2, Text: "x"}},
		"a long one": {
			"a\n" + long + "x" + long, protocol.TextMatch{Start: 2002, End: 2003, Line: 1, LineStart: 1902, Text: long[:100] + "x" + long[:398]},
		},
		"the end of a long one": {
			long + "x", protocol.TextMatch{Start: 2000, End: 2001, Line: 0, LineStart: 1502, Text: long[:498] + "x"},
		},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			// Arrange
			p, _ := patternOf(protocol.SearchText{Query: "x"})
			s := &search{reader: reader{pattern: p}}

			// Act
			found := s.look([]byte(test.text), 10)

			// Assert
			if len(found.matches) != 1 || found.matches[0] != test.want {
				t.Errorf("got %+v, want %+v", found.matches, test.want)
			}
		})
	}
}

func TestEveryMatchHasItsOwnLine(t *testing.T) {
	// Arrange
	random := rand.New(rand.NewPCG(1, 2)) //nolint:gosec // G404: the same texts each time.
	pieces := []string{"x", "a", "\n", "\r\n", " ", "\r", "é"}
	for _, query := range []string{"x", `x\n?`, `\w+`} {
		for range 2000 {
			var made strings.Builder
			for range random.IntN(20) {
				made.WriteString(pieces[random.IntN(len(pieces))])
			}
			text := made.String()
			p, _ := patternOf(protocol.SearchText{Query: query, Regex: true})
			s := &search{reader: reader{pattern: p}}

			// Act
			found := s.look([]byte(text), 1000)

			// Assert
			for _, match := range found.matches {
				before := text[:match.Start]
				line := text[strings.LastIndex(before, "\n")+1:]
				line, _, _ = strings.Cut(line, "\n")
				if match.Line != int64(strings.Count(before, "\n")) || !strings.HasPrefix(line, match.Text) ||
					int(match.LineStart) != strings.LastIndex(before, "\n")+1 {
					t.Fatalf("%q in %q got %+v", query, text, match)
				}
			}
		}
	}
}

func TestALiteralIsFoundWhereverItIs(t *testing.T) {
	// Arrange
	random := rand.New(rand.NewPCG(3, 4)) //nolint:gosec // G404: the same.
	letters := "abAB.x"
	made := func(atMost int) string {
		text := make([]byte, 1+random.IntN(atMost))
		for i := range text {
			text[i] = letters[random.IntN(len(letters))]
		}
		return string(text)
	}
	for range 30_000 {
		text, wanted := made(30), made(4)
		for _, foldsCase := range []bool{false, true} {
			var want []int
			for at := range len(text) {
				end := at + len(wanted)
				if end <= len(text) && (text[at:end] == wanted || (foldsCase && strings.EqualFold(text[at:end], wanted))) {
					want = append(want, at)
				}
			}

			// Act
			var got []int
			finder := literalOf(wanted, foldsCase).in([]byte(text))
			for at := finder.next(0); at >= 0; at = finder.next(at + 1) {
				got = append(got, at)
			}

			// Assert
			if !slices.Equal(got, want) {
				t.Fatalf("%q in %q, folding %v: got %v, want %v", wanted, text, foldsCase, got, want)
			}
		}
	}
}

// TestLeavingFilesOutChangesNothing checks that a file without what a pattern needs has no match in it.
func TestLeavingFilesOutChangesNothing(t *testing.T) {
	// Arrange
	random := rand.New(rand.NewPCG(5, 6)) //nolint:gosec // G404: the same.
	var patterns []*pattern
	for _, query := range []string{`ab+c`, `(ab|ac)x`, `(?:abc)?x`, `(abc)+x`, `(abc){0,2}b`, `(abc){1,2}`, `ab\ncx`, `[ab]bc`, `b(c|)x`, `(?-i)bcx`} {
		p, refusal := patternOf(protocol.SearchText{Query: query, Regex: true})
		if refusal != nil {
			t.Fatal(refusal)
		}
		patterns = append(patterns, p)
	}
	for range 20_000 {
		text := make([]byte, random.IntN(12))
		for i := range text {
			text[i] = "abcxABC\n"[random.IntN(8)]
		}
		for _, p := range patterns {
			// Act
			found := p.find(text, 1)

			// Assert
			if len(found) > 0 && p.needed != nil && p.needed.in(text).next(0) < 0 {
				t.Fatalf("%v matches %q, which doesn't have %q", p.regex, text, p.needed.text)
			}
		}
	}
}

func TestReturnsAreCountedBackIn(t *testing.T) {
	// Arrange
	original := []byte("a\r\n\r\nb\nc\r\r\nd\r")

	// Act
	without, dropped := withoutReturns(original)

	// Assert
	if string(without) != "a\n\nb\nc\r\nd\r" {
		t.Fatalf("got %q", without)
	}
	for at := range len(without) {
		if back := inOriginal(dropped, at); without[at] != '\n' && original[back] != without[at] {
			t.Errorf("place %d of %q became %d", at, without, back)
		} else if without[at] == '\n' && !bytes.HasPrefix(original[back:], []byte("\r\n")) && original[back] != '\n' {
			t.Errorf("the line ending at %d became %d", at, back)
		}
	}
	if end := inOriginal(dropped, len(without)); end != len(original) {
		t.Errorf("the end became %d", end)
	}
}
