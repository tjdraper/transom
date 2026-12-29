package merging

import (
	"math/rand/v2"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/protocoltest"
)

type conflictCase struct {
	Start protocol.ByteOffset `json:"start"`
	End   protocol.ByteOffset `json:"end"`
	Other string              `json:"other"`
}

func found(theirs string, merged Merged) []conflictCase {
	var conflicts []conflictCase
	for _, conflict := range merged.Conflicts {
		conflicts = append(conflicts, conflictCase{conflict.Start, conflict.End, theirs[conflict.TheirStart:conflict.TheirEnd]})
	}
	return conflicts
}

func TestMergingTable(t *testing.T) {
	var table struct {
		Description string `json:"description"`
		Cases       []struct {
			Name      string         `json:"name"`
			Base      string         `json:"base"`
			Mine      string         `json:"mine"`
			Theirs    string         `json:"theirs"`
			Result    string         `json:"result"`
			Conflicts []conflictCase `json:"conflicts"`
		} `json:"cases"`
	}
	protocoltest.Table(t, "merging.json", &table)
	for _, test := range table.Cases {
		t.Run(test.Name, func(t *testing.T) {
			// Act
			merged := Merge(test.Base, test.Mine, test.Theirs)

			// Assert
			if merged.Text != test.Result {
				t.Errorf("got %q, want %q", merged.Text, test.Result)
			}
			if got := found(test.Theirs, merged); !slices.Equal(got, test.Conflicts) {
				t.Errorf("got the conflicts %+v, want %+v", got, test.Conflicts)
			}
		})
	}
}

// made is a short text of few different lines, so that they repeat, sometimes with no last newline.
func made(random *rand.Rand) string {
	var text strings.Builder
	for range random.IntN(9) {
		text.WriteString([]string{"a", "b", "c", "\u00e9", ""}[random.IntN(5)] + "\n")
	}
	return strings.TrimSuffix(text.String(), []string{"\n", ""}[random.IntN(2)])
}

func edited(random *rand.Rand, text string) string {
	cut := linesOf(text)
	var result strings.Builder
	for i := range cut.count() {
		switch random.IntN(8) {
		case 0:
		case 1:
			result.WriteString("x\n")
		case 2:
			result.WriteString([]string{"y\n", "a\n"}[random.IntN(2)] + cut.line(i))
		default:
			result.WriteString(cut.line(i))
		}
	}
	return result.String() + []string{"", "", "z", "z\n"}[random.IntN(4)]
}

func TestNothingIsLostInAnyMerge(t *testing.T) {
	random := rand.New(rand.NewPCG(1, 2)) //nolint:gosec // G404: only made-up texts come from it.
	for range 200_000 {
		base := made(random)
		mine, theirs := edited(random, base), edited(random, base)

		merged, swapped := Merge(base, mine, theirs), Merge(base, theirs, mine)

		if got := Merge(base, mine, base); got.Text != mine || len(got.Conflicts) > 0 {
			t.Fatalf("%q with only mine, %q, became %+v", base, mine, got)
		}
		if got := Merge(base, base, theirs); got.Text != theirs || len(got.Conflicts) > 0 {
			t.Fatalf("%q with only theirs, %q, became %+v", base, theirs, got)
		}
		// Taking the other side of every conflict is the same as having merged the other way around.
		other := takeTheirs(t, merged, theirs)
		if other != swapped.Text {
			t.Fatalf("%q, %q, and %q became %+v, whose other side is %q, and the other way around %+v",
				base, mine, theirs, merged, other, swapped)
		}
		for _, conflict := range merged.Conflicts {
			for _, at := range []protocol.ByteOffset{conflict.Start, conflict.End} {
				if at > 0 && int(at) < len(merged.Text) && merged.Text[at-1] != '\n' {
					t.Fatalf("%q, %q, and %q have a conflict that isn't of whole lines: %+v", base, mine, theirs, merged)
				}
			}
		}
	}
}

func takeTheirs(t *testing.T, merged Merged, theirs string) string {
	t.Helper()
	var changes []protocol.Change
	for _, conflict := range merged.Conflicts {
		changes = append(changes, protocol.Change{
			Start: conflict.Start, End: conflict.End, Text: theirs[conflict.TheirStart:conflict.TheirEnd],
		})
	}
	text, err := protocol.Apply(merged.Text, changes)
	if err != nil {
		t.Fatal(err)
	}
	return text
}

func TestChangesMakeTheOtherText(t *testing.T) {
	random := rand.New(rand.NewPCG(3, 4)) //nolint:gosec // G404: the same.
	for range 100_000 {
		from := made(random)
		to := edited(random, from)

		text, err := protocol.Apply(from, Changes(from, to))

		if err != nil || text != to {
			t.Fatalf("%q to %q gave %v, which makes %q, %v", from, to, Changes(from, to), text, err)
		}
	}
}

func TestLinesThatDidNotChangeAreFoundWhereTheyWere(t *testing.T) {
	random := rand.New(rand.NewPCG(5, 6)) //nolint:gosec // G404: the same.
	for range 100_000 {
		from := made(random)
		to := edited(random, from)
		cut := linesOf(to)
		first := random.IntN(cut.count() + 1)
		last := first + random.IntN(cut.count()-first+1)

		start, end, ok := Unchanged(from, to, cut.offset(first), cut.offset(last))

		if ok && from[start:end] != cut.between(first, last) {
			t.Fatalf("lines %d to %d of %q aren't %q of %q", first, last, to, from[start:end], from)
		}
	}
}

func TestAConflictWhoseLinesChangeAgainIsReplaced(t *testing.T) {
	// Arrange
	first := Merge("one\ntwo\nthree\nend\n", "one\n2\n3\nend\n", "one\nTWO\nTHREE\nend\n")
	conflict := first.Conflicts[0]
	known := Known{Start: conflict.Start, End: conflict.End, BaseStart: conflict.TheirStart, BaseEnd: conflict.TheirEnd}

	// Act
	again := Merge("one\nTWO\nTHREE\nend\n", first.Text, "one\nTWO\nfour\nend\n", known)
	elsewhere := Merge("one\nTWO\nTHREE\nend\n", first.Text, "one!\nTWO\nTHREE\nend\n", known)
	settled := Merge("one\nTWO\nTHREE\nend\n", first.Text, "one\n2\n3\nend\n", known)

	// Assert
	if got := found("one\nTWO\nfour\nend\n", again); !slices.Equal(got, []conflictCase{{4, 8, "TWO\nfour\n"}}) || !slices.Equal(again.Replaced, []int{0}) {
		t.Errorf("a change in it gave %+v", again)
	}
	if elsewhere.Text != "one!\n2\n3\nend\n" || len(elsewhere.Conflicts)+len(elsewhere.Replaced) > 0 {
		t.Errorf("a change elsewhere gave %+v", elsewhere)
	}
	if len(settled.Conflicts) > 0 || !slices.Equal(settled.Replaced, []int{0}) {
		t.Errorf("the file agreeing gave %+v", settled)
	}
}

// Whatever two places an earlier conflict has, they stand against each other, and nothing goes.
func TestAKnownConflictHoldsWhereverItIs(t *testing.T) {
	random := rand.New(rand.NewPCG(9, 10)) //nolint:gosec // G404: the same.
	for range 200_000 {
		base := made(random)
		mine, theirs := edited(random, base), edited(random, base)
		var known []Known
		for range 1 + random.IntN(2) {
			known = append(known, Known{})
			last := &known[len(known)-1]
			last.Start, last.End = someLines(random, mine)
			last.BaseStart, last.BaseEnd = someLines(random, base)
		}

		merged := Merge(base, mine, theirs, known...)

		if same := Merge(base, mine, base, known...); same.Text != mine || len(same.Conflicts)+len(same.Replaced) > 0 {
			t.Fatalf("%q, %q, and %+v, with nothing new, became %+v", base, mine, known, same)
		}
		for i, conflict := range known {
			if !slices.Contains(merged.Replaced, i) && !strings.Contains(merged.Text, mine[conflict.Start:conflict.End]) {
				t.Fatalf("%q, %q, %q, and %+v lost mine in %+v", base, mine, theirs, known, merged)
			}
		}
	}
}

func someLines(random *rand.Rand, text string) (start, end protocol.ByteOffset) {
	cut := linesOf(text)
	first := random.IntN(cut.count() + 1)
	return cut.offset(first), cut.offset(first + random.IntN(cut.count()-first+1))
}

func TestALargeFileIsMergedInTime(t *testing.T) {
	// Arrange
	random := rand.New(rand.NewPCG(7, 8)) //nolint:gosec // G404: the same.
	texts := make([]strings.Builder, 3)
	for range 200_000 {
		line := strings.Repeat("x", random.IntN(40)) + "\n"
		for i := range texts {
			if i > 0 && random.IntN(5) == 0 {
				_, _ = texts[i].WriteString(strings.Repeat("y", random.IntN(40)) + "\n")
			} else {
				_, _ = texts[i].WriteString(line)
			}
		}
	}
	started := time.Now()

	// Act
	Merge(texts[0].String(), texts[1].String(), texts[2].String())

	// Assert
	if took := time.Since(started); took > 20*time.Second {
		t.Errorf("it took %v", took)
	} else {
		t.Logf("it took %v", took)
	}
}
