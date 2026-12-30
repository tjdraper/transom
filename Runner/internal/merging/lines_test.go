package merging

import (
	"fmt"
	"math/rand/v2"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/rope"
)

func TestALineIsFoundWhereItStarts(t *testing.T) {
	random := rand.New(rand.NewPCG(11, 12)) //nolint:gosec // G404: only made-up texts come from it.
	for range 20_000 {
		text := made(random)
		cut, each := cutUp(text)

		if got := strings.Join(each, ""); got != text || len(each) != cut.count() {
			t.Fatalf("%q was cut into %d lines, %q", text, cut.count(), each)
		}
		for i, line := range each {
			if at := cut.offset(i); cut.at(at) != i || !strings.HasPrefix(text[at:], line) {
				t.Fatalf("line %d of %q isn't at %d", i, text, at)
			}
		}
	}
}

// An edit far into a large text can't cost what the text does.
func TestALittleChangeToALargeTextIsQuick(t *testing.T) {
	// Arrange
	base := rope.New(strings.Repeat("a line that's in it very often\n", 3_000_000))
	middle := base.LineStart(base.Newlines() / 2)
	mine := base.Replace(middle, middle, rope.New("mine\n"))
	theirs := base.Replace(100, 101, rope.New("!"))
	var took []time.Duration

	// Act
	for range 20 {
		started := time.Now()
		if merged := Merge(base, mine, theirs); len(merged.Conflicts) > 0 || merged.Text.Size() != mine.Size() {
			t.Fatal("it wasn't merged")
		}
		took = append(took, time.Since(started))
	}

	// Assert
	if slices.Sort(took); took[len(took)/2] > 5*time.Millisecond {
		t.Errorf("it took %v", took[len(took)/2])
	}
}

// Whatever the windows are, the changes make the other text, and no line that's the same is lost between two.
func TestComparingInWindowsIsRight(t *testing.T) {
	random := rand.New(rand.NewPCG(13, 14)) //nolint:gosec // G404: the same.
	for range 100_000 {
		from := made(random) + made(random) + made(random)
		to := edited(random, from)
		before, was := cutUp(from)
		after, is := cutUp(to)

		hunks := compareInWindows(before, after, hunk{0, len(was), 0, len(is)}, 1+random.IntN(6))

		var text strings.Builder
		at := 0
		for _, found := range hunks {
			if found.fromStart < at {
				t.Fatalf("%q to %q gave %v, which overlap", from, to, hunks)
			}
			text.WriteString(strings.Join(was[at:found.fromStart], "") + strings.Join(is[found.toStart:found.toEnd], ""))
			at = found.fromEnd
		}
		text.WriteString(strings.Join(was[at:], ""))
		if text.String() != to {
			t.Fatalf("%q to %q gave %v, which makes %q", from, to, hunks, text.String())
		}
	}
}

// A program that rewrites every line of a large file can't take all of the computer's memory, or forever.
func TestALargeTextWhoseEveryLineChangedIsMerged(t *testing.T) {
	// Arrange
	var before, after strings.Builder
	const count = 1_000_000
	for i := range count {
		fmt.Fprintf(&before, "line %d of a log\n", i)
		fmt.Fprintf(&after, "# line %d of a log\n", i)
	}
	base, theirs := rope.New(before.String()), rope.New(after.String())
	middle := base.LineStart(count / 2)
	mine := base.Replace(middle, middle+4, rope.New("mine"))
	started := time.Now()

	// Act
	merged := Merge(base, mine, theirs)
	changes := Changes(mine, merged.Text)

	// Assert
	text := merged.Text.String()
	if len(merged.Conflicts) != 1 || !strings.HasPrefix(text, "# line 0 ") || !strings.HasSuffix(text, "\n# line 999999 of a log\n") {
		t.Fatalf("there are %d conflicts", len(merged.Conflicts))
	}
	if conflict := merged.Conflicts[0]; text[conflict.Start:conflict.End] != "mine 500000 of a log\n" {
		t.Errorf("the conflict is %q", text[conflict.Start:min(conflict.End, conflict.Start+100)])
	}
	if made, err := protocol.Apply(mine, changes); err != nil || !rope.Equal(made, merged.Text) || len(changes) > 4 {
		t.Errorf("%d changes were made, %v", len(changes), err)
	}
	if took := time.Since(started); took > 20*time.Second {
		t.Errorf("it took %v", took)
	}
}
