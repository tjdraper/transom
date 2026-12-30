package merging

import (
	"cmp"
	"slices"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/rope"
)

// Conflict is lines that both sides changed differently: where they are in the merged text, which has
// mine, and in theirs.
type Conflict struct {
	Start, End           protocol.ByteOffset
	TheirStart, TheirEnd protocol.ByteOffset
}

// Known is a conflict from an earlier merge, where the lines from Start to End of mine stand against
// those from BaseStart to BaseEnd of the base.
type Known struct {
	Start, End         protocol.ByteOffset
	BaseStart, BaseEnd protocol.ByteOffset
}

// Merged is the two sides' changes in one text.
type Merged struct {
	Text      rope.Rope
	Conflicts []Conflict
	// Replaced are the known conflicts whose lines theirs changed again, by their index. The new
	// conflicts cover the lines of those that aren't settled now.
	Replaced []int
}

// side is a hunk of one side, or a known conflict standing in for some of mine.
type side struct {
	hunk

	isMine bool
	known  []int
}

// Merge makes both sides' changes to base. Where they differ over the same lines, mine stay.
func Merge(base, mine, theirs rope.Rope, known ...Known) Merged {
	m := merger{base: lines{base}, mine: lines{mine}, theirs: lines{theirs}}
	sides := m.mySides(known)
	ours := sides
	isAlone := func(joined hunk) bool {
		first, _ := slices.BinarySearchFunc(ours, joined.fromStart, func(s side, line int) int { return cmp.Compare(s.fromEnd, line) })
		return first == len(ours) || ours[first].fromStart > joined.fromEnd
	}
	for _, found := range joinTouching(compare(m.base, m.theirs), isAlone) {
		sides = append(sides, side{hunk: found})
	}
	// An insertion goes before what replaces the line after it.
	slices.SortStableFunc(sides, func(a, b side) int {
		return cmp.Or(cmp.Compare(a.fromStart, b.fromStart), cmp.Compare(a.fromEnd, b.fromEnd))
	})
	for start := 0; start < len(sides); {
		end := start + 1
		for end < len(sides) && m.meets(sides[start:end], sides[end]) {
			end++
		}
		m.take(sides[start:end])
		start = end
	}
	m.result.Text = m.text.Append(m.mine.between(m.written, m.mine.count()))
	return m.result
}

type merger struct {
	base, mine, theirs lines
	text               rope.Rope
	// written is how many lines of mine are in the text already, or were replaced.
	written int
	// myShift and theirShift take a line of base to the same one of each side, after the last change.
	myShift, theirShift int
	result              Merged
}

// mySides are my changes, with each known conflict as one of them. Only what's between those is
// compared, so nothing in the comparison can disagree with where they are.
func (m *merger) mySides(known []Known) []side {
	var conflicts []side
	for i, conflict := range known {
		conflicts = append(conflicts, side{isMine: true, known: []int{i}, hunk: hunk{
			m.base.at(conflict.BaseStart), m.base.at(conflict.BaseEnd), m.mine.at(conflict.Start), m.mine.at(conflict.End),
		}})
	}
	slices.SortStableFunc(conflicts, func(a, b side) int {
		return cmp.Or(cmp.Compare(a.toStart, b.toStart), cmp.Compare(a.fromStart, b.fromStart))
	})
	var apart []side
	for _, next := range conflicts {
		// Two that share lines on either side are one.
		for len(apart) > 0 {
			last := apart[len(apart)-1]
			if last.fromEnd <= next.fromStart && last.toEnd <= next.toStart {
				break
			}
			next.hunk, next.known = joined(last.hunk, next.hunk), append(last.known, next.known...)
			apart = apart[:len(apart)-1]
		}
		apart = append(apart, next)
	}
	var sides []side
	before := hunk{}
	add := func(until hunk) {
		for _, found := range compareBetween(m.base, m.mine, hunk{before.fromEnd, until.fromStart, before.toEnd, until.toStart}) {
			sides = append(sides, side{hunk: found, isMine: true})
		}
	}
	for _, conflict := range apart {
		add(conflict.hunk)
		sides = append(sides, conflict)
		before = conflict.hunk
	}
	add(hunk{fromStart: m.base.count(), toStart: m.mine.count()})
	return sides
}

func joined(a, b hunk) hunk {
	return hunk{min(a.fromStart, b.fromStart), max(a.fromEnd, b.fromEnd), min(a.toStart, b.toStart), max(a.toEnd, b.toEnd)}
}

// meets reports whether a change is to the same lines as any of the other side's in a group.
func (m *merger) meets(group []side, next side) bool {
	return slices.ContainsFunc(group, func(other side) bool {
		return other.isMine != next.isMine && (overlaps(other.hunk, next.hunk) || m.wouldRunOn(other, next) || m.wouldRunOn(next, other))
	})
}

func overlaps(a, b hunk) bool {
	if a.fromStart == a.fromEnd && b.fromStart == b.fromEnd {
		return a.fromStart == b.fromStart
	}
	return a.fromStart < b.fromEnd && b.fromStart < a.fromEnd
}

// wouldRunOn is for a side that leaves the last line with no newline, while the other adds lines after
// it. Taking both would join two lines into one.
func (m *merger) wouldRunOn(last, added side) bool {
	end := m.base.count()
	if last.fromEnd != end || last.fromStart == end || added.fromStart != end {
		return false
	}
	text := m.of(last).between(last.toStart, last.toEnd)
	return text.Size() > 0 && text.LineStart(text.Newlines()) < text.Size()
}

func (m *merger) of(from side) lines {
	if from.isMine {
		return m.mine
	}
	return m.theirs
}

// take deals with changes to the same lines, or with a single one.
func (m *merger) take(group []side) {
	start, end := group[0].fromStart, group[0].fromEnd
	myShift, theirShift := m.myShift, m.theirShift
	isMine, isTheirs := false, false
	var known []int
	for _, change := range group {
		start, end = min(start, change.fromStart), max(end, change.fromEnd)
		if change.isMine {
			isMine = true
			m.myShift = change.toEnd - change.fromEnd
			known = append(known, change.known...)
		} else {
			isTheirs = true
			m.theirShift = change.toEnd - change.fromEnd
		}
	}
	if !isTheirs {
		return
	}
	mineStart, mineEnd := start+myShift, end+m.myShift
	theirStart, theirEnd := start+theirShift, end+m.theirShift
	m.text = m.text.Append(m.mine.between(m.written, mineStart))
	m.written = mineEnd
	at := protocol.ByteOffset(m.text.Size())
	theirs := m.theirs.between(theirStart, theirEnd)
	if !isMine {
		m.text = m.text.Append(theirs)
		return
	}
	mine := m.mine.between(mineStart, mineEnd)
	m.text = m.text.Append(mine)
	m.result.Replaced = append(m.result.Replaced, known...)
	if rope.Equal(mine, theirs) {
		return
	}
	conflict := Conflict{
		Start: at, End: at + protocol.ByteOffset(mine.Size()),
		TheirStart: m.theirs.offset(theirStart), TheirEnd: m.theirs.offset(theirEnd),
	}
	// Neighboring ones are easier to settle as one.
	if before := len(m.result.Conflicts) - 1; before >= 0 {
		last := &m.result.Conflicts[before]
		if last.End == conflict.Start && last.TheirEnd == conflict.TheirStart {
			last.End, last.TheirEnd = conflict.End, conflict.TheirEnd
			return
		}
	}
	m.result.Conflicts = append(m.result.Conflicts, conflict)
}

// Differences are the lines two texts don't agree on, with nothing to say which side changed them.
func Differences(mine, theirs rope.Rope) []Conflict {
	ours, others := lines{mine}, lines{theirs}
	var conflicts []Conflict
	for _, found := range compare(ours, others) {
		conflict := Conflict{
			Start: ours.offset(found.fromStart), End: ours.offset(found.fromEnd),
			TheirStart: others.offset(found.toStart), TheirEnd: others.offset(found.toEnd),
		}
		if last := len(conflicts) - 1; last >= 0 && conflicts[last].End == conflict.Start && conflicts[last].TheirEnd == conflict.TheirStart {
			conflicts[last].End, conflicts[last].TheirEnd = conflict.End, conflict.TheirEnd
			continue
		}
		conflicts = append(conflicts, conflict)
	}
	return conflicts
}
