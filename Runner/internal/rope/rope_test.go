package rope

import (
	"bytes"
	"crypto/sha256"
	"errors"
	"io"
	"math/rand/v2"
	"strings"
	"testing"
	"unicode/utf8"
)

func made(random *rand.Rand, atMost int) string {
	var text strings.Builder
	for size := random.IntN(atMost); text.Len() < size; {
		text.WriteString([]string{"a", "line\n", "\u00e9", "\u65e5\u672c", "\U0001F600", "\n", strings.Repeat("long ", 50)}[random.IntN(7)])
	}
	return text.String()
}

func boundary(random *rand.Rand, text string) int {
	at := random.IntN(len(text) + 1)
	for at < len(text) && !utf8.RuneStart(text[at]) {
		at--
	}
	return at
}

// check compares everything a rope says with what the same string would.
func check(t *testing.T, random *rand.Rand, r Rope, text string) {
	t.Helper()
	if r.String() != text || r.Size() != int64(len(text)) || r.Newlines() != int64(strings.Count(text, "\n")) {
		t.Fatal("the text isn't the same")
	}
	at := random.IntN(len(text) + 1)
	line := r.Line(int64(at))
	if line != int64(strings.Count(text[:at], "\n")) {
		t.Fatalf("the line at %d is %d", at, line)
	}
	if start := r.LineStart(line); start != int64(strings.LastIndexByte(text[:at], '\n')+1) {
		t.Fatalf("line %d starts at %d", line, start)
	}
	if isBoundary := at == len(text) || utf8.RuneStart(text[at]); r.IsBoundary(int64(at)) != isBoundary {
		t.Fatalf("whether %d is a boundary isn't %v", at, isBoundary)
	}
	some := make([]byte, random.IntN(100))
	count, err := r.ReadAt(some, int64(at))
	if want := text[at:min(len(text), at+len(some))]; string(some[:count]) != want || errors.Is(err, io.EOF) != (count < len(some)) {
		t.Fatalf("reading at %d gave %q, %v", at, some[:count], err)
	}
	for chunk := range r.Chunks() {
		if !utf8.ValidString(chunk) || chunk == "" {
			t.Fatalf("a chunk is %q", chunk)
		}
	}
	if r.root != nil && r.root.height > 40 {
		t.Fatalf("the tree is %d high", r.root.height)
	}
}

func TestARopeIsTheSameAsAString(t *testing.T) {
	random := rand.New(rand.NewPCG(1, 2)) //nolint:gosec // G404: only made-up texts come from it.
	for range 60 {
		text := made(random, 60_000)
		r, source := New(text), &Source{}
		original := r.From(source)
		r = original
		for range 60 {
			start, end := boundary(random, text), boundary(random, text)
			if start > end {
				start, end = end, start
			}
			if random.IntN(4) > 0 {
				end = min(end, start+random.IntN(10))
				for end > start && end < len(text) && !utf8.RuneStart(text[end]) {
					end--
				}
			}
			added := made(random, []int{2, 50, 40_000}[random.IntN(3)])
			before, beforeText := r, text

			r = r.Replace(int64(start), int64(end), New(added))
			text = text[:start] + added + text[end:]

			check(t, random, r, text)
			check(t, random, before, beforeText)
			if got := r.Slice(int64(start), int64(start+len(added))).String(); got != added {
				t.Fatalf("what was added is %q", got)
			}
			if Equal(r, before) != (text == beforeText) {
				t.Fatal("whether they're the same is wrong")
			}
			back, ok := OfParts(r.Parts(source), original)
			if !ok || back.String() != text {
				t.Fatal("it isn't what its parts are")
			}
		}
		if r.Hash() != sha256.Sum256([]byte(text)) {
			t.Fatal("the hash is wrong")
		}
	}
}

func TestWhatIsTheSameAtEitherEndIsFound(t *testing.T) {
	random := rand.New(rand.NewPCG(3, 4)) //nolint:gosec // G404: the same.
	for range 3000 {
		one := []byte(strings.Repeat("ab", random.IntN(30_000)))
		other := bytes.Clone(one)
		if len(other) > 0 && random.IntN(5) > 0 {
			other[random.IntN(len(other))] = 'x'
		}
		if random.IntN(2) == 0 {
			other = append(other, 'y')
		}
		start := 0
		for start < min(len(one), len(other)) && one[start] == other[start] {
			start++
		}
		end := 0
		for end < min(len(one), len(other)) && one[len(one)-1-end] == other[len(other)-1-end] {
			end++
		}
		a, b := New(string(one)), New(string(other))
		// The same text, held in other pieces.
		at := int64(random.IntN(len(one) + 1))
		a = a.Slice(0, at).Append(a.Slice(at, a.Size()))

		if got := SameStart(a, b); got != int64(start) {
			t.Fatalf("%d bytes are the same from the start, and it said %d", start, got)
		}
		if got := SameEnd(a, b); got != int64(end) {
			t.Fatalf("%d bytes are the same from the end, and it said %d", end, got)
		}
	}
}

func TestATextThatComesInPiecesIsNeverCutInACharacter(t *testing.T) {
	random := rand.New(rand.NewPCG(5, 6)) //nolint:gosec // G404: the same.
	for range 300 {
		text := made(random, 50_000)
		if random.IntN(3) == 0 {
			// Bytes that aren't UTF-8 come out as they went in too.
			text += "\xff\xfe\xe6\x97"
		}
		var b Builder
		for left := text; left != ""; {
			size := min(len(left), 1+random.IntN(5000))
			b.Add(left[:size])
			left = left[size:]
		}

		r := b.Rope()

		if r.String() != text {
			t.Fatal("the text isn't the same")
		}
		if utf8.ValidString(text) {
			check(t, random, r, text)
		}
	}
}

func TestPartsThatDoNotFitAreRefused(t *testing.T) {
	source := New("twelve bytes")
	for _, parts := range [][]Part{{{At: 0, Size: 13}}, {{At: -1, Size: 2}}, {{At: 13, Size: 1}}, {{At: 1, Size: 1<<63 - 1}}} {
		if _, ok := OfParts(parts, source); ok {
			t.Errorf("%+v were taken", parts)
		}
	}
}

// What an edit keeps is a few small nodes, however long the text is.
func TestAnEditKeepsAlmostNothing(t *testing.T) {
	text := New(strings.Repeat("a line of a long text\n", 1_000_000))
	result := testing.Benchmark(func(b *testing.B) {
		for i := range b.N {
			at := int64(i*7919) % text.Size()
			text = text.Replace(at, at, New("x"))
		}
	})
	if perEdit := result.AllocedBytesPerOp(); perEdit > 16<<10 {
		t.Errorf("an edit takes %d bytes", perEdit)
	}
}
