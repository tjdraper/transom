package documents

import (
	"crypto/rand"
	"slices"
	"strings"

	"github.com/tjdraper/transom/Runner/internal/merging"
	"github.com/tjdraper/transom/Runner/internal/protocol"
)

func newConflict(start, end protocol.ByteOffset, other string, from protocol.Source) conflict {
	return conflict{ID: "x_" + rand.Text()[:12], Start: start, End: end, Other: &other, From: from}
}

// moveConflicts takes conflicts along with changes to the document's text, and drops the ones that
// both sides agree on now.
func moveConflicts(conflicts []conflict, changes []protocol.Change, text string) []conflict {
	moved := make([]conflict, 0, len(conflicts))
	for _, conflict := range conflicts {
		conflict.Start, conflict.End = moveLines(conflict.Start, conflict.End, changes, text)
		moved = append(moved, conflict)
	}
	return withoutSettled(moved, text)
}

func withoutSettled(conflicts []conflict, text string) []conflict {
	return slices.DeleteFunc(conflicts, func(c conflict) bool { return text[c.Start:c.End] == *c.Other })
}

// moveLines finds where whole lines are once changes are made, in the text they make. It takes in all
// of any line that's partly theirs now.
func moveLines(start, end protocol.ByteOffset, changes []protocol.Change, text string) (protocol.ByteOffset, protocol.ByteOffset) {
	isEmpty := start == end
	newStart, newEnd := start, end
	moved := protocol.ByteOffset(0)
	for _, change := range changes {
		grown := moved + protocol.ByteOffset(len(change.Text)) - (change.End - change.Start)
		// What's added just before the lines, or just after them, isn't one of them.
		switch {
		case change.End <= start:
			newStart = start + grown
		case change.Start < start:
			newStart = change.Start + moved
		}
		switch {
		case change.End < end || (change.End == end && change.Start < end):
			newEnd = end + grown
		case change.Start < end:
			newEnd = change.Start + moved + protocol.ByteOffset(len(change.Text))
		}
		moved = grown
	}
	if isEmpty {
		at := lineStart(text, newStart)
		return at, at
	}
	newStart = lineStart(text, newStart)
	return newStart, max(newStart, lineEnd(text, newStart, newEnd))
}

func lineStart(text string, at protocol.ByteOffset) protocol.ByteOffset {
	at = max(0, min(at, protocol.ByteOffset(len(text))))
	return protocol.ByteOffset(strings.LastIndexByte(text[:at], '\n') + 1)
}

// lineEnd is the first end of a line at or after at.
func lineEnd(text string, start, at protocol.ByteOffset) protocol.ByteOffset {
	at = max(start, min(at, protocol.ByteOffset(len(text))))
	if at == start || text[at-1] == '\n' {
		return at
	}
	next := strings.IndexByte(text[at:], '\n')
	if next < 0 {
		return protocol.ByteOffset(len(text))
	}
	return at + protocol.ByteOffset(next) + 1
}

// conflictWith makes a conflict with the lines from start to end of the text before, which are still
// kept as the file's when that's what they are.
func (i *image) conflictWith(at merging.Conflict, before string, who string) conflict {
	other := before[at.TheirStart:at.TheirEnd]
	if i.HasBase && !i.IsMissing {
		if start, end, ok := merging.Unchanged(i.Base, before, at.TheirStart, at.TheirEnd); ok {
			made := newConflict(at.Start, at.End, other, protocol.Source{Kind: "file"})
			made.FileStart, made.FileEnd = start, end
			return made
		}
	}
	return newConflict(at.Start, at.End, other, protocol.Source{Kind: "device", Name: who})
}

// whoChanged is the device that last changed the lines from start to end of the current text, since a
// version.
func (i *image) whoChanged(start, end protocol.ByteOffset, since protocol.Version, otherwise string) string {
	last := ""
	version := i.Version
	for _, before := range slices.Backward(i.Past) {
		if before.isBranch() || before.From != version || before.Version < since {
			continue
		}
		if before.By.Name != "" && last == "" {
			last = before.By.Name
		}
		for _, change := range before.Changes {
			if before.By.Name != "" && change.Start <= end && change.End >= start {
				return before.By.Name
			}
		}
		shift := protocol.ByteOffset(0)
		for _, change := range before.Changes {
			if change.End <= start {
				shift += protocol.ByteOffset(len(change.Text)) - (change.End - change.Start)
			}
		}
		start, end = start+shift, end+shift
		version = before.Version
	}
	if last != "" {
		return last
	}
	return otherwise
}

// takeFile merges the file's new text into the document, and gives the changes that made to it.
func (d *draft) takeFile(text string) (changes []protocol.Change, err error) {
	var merged merging.Merged
	var known []merging.Known
	var knownAt []int
	before := d.Text
	if d.HasBase {
		for i, conflict := range d.Conflicts {
			if conflict.isFromFile() {
				knownAt = append(knownAt, i)
				known = append(known, merging.Known{Start: conflict.Start, End: conflict.End, BaseStart: conflict.FileStart, BaseEnd: conflict.FileEnd})
			}
		}
		merged = merging.Merge(d.Base, d.Text, text, known...)
	} else {
		merged = merging.Merged{Text: d.Text, Conflicts: merging.Differences(d.Text, text)}
	}
	changes = merging.Changes(before, merged.Text)
	fileChanges := merging.Changes(d.Base, text)

	replaced := map[string]bool{}
	for _, i := range merged.Replaced {
		replaced[d.Conflicts[knownAt[i]].ID] = true
	}
	conflicts := slices.DeleteFunc(d.Conflicts, func(c conflict) bool { return replaced[c.ID] })
	conflicts = moveConflicts(conflicts, changes, merged.Text)
	for i := range conflicts {
		if conflicts[i].isFromFile() {
			conflicts[i].FileStart, conflicts[i].FileEnd = moveLines(conflicts[i].FileStart, conflicts[i].FileEnd, fileChanges, text)
		}
	}
	for _, at := range merged.Conflicts {
		made := newConflict(at.Start, at.End, text[at.TheirStart:at.TheirEnd], protocol.Source{Kind: "file"})
		made.FileStart, made.FileEnd = at.TheirStart, at.TheirEnd
		conflicts = append(conflicts, made)
	}
	d.Conflicts = inOrder(conflicts)

	if len(changes) > 0 {
		if err := d.do(operation{Kind: advance, Version: d.Highest + 1, Changes: changes, By: protocol.Source{Kind: "file"}}); err != nil {
			return nil, err
		}
	}
	d.HasBase, d.IsUnsaved = true, false
	return changes, d.do(operation{Kind: rebase, Changes: fileChanges})
}

func inOrder(conflicts []conflict) []conflict {
	slices.SortStableFunc(conflicts, func(a, b conflict) int { return int(a.Start - b.Start) })
	return conflicts
}
