// Package rope holds texts so that changing one shares everything the change leaves alone. Copying a
// rope is copying a pointer, and nothing about one ever changes, so any goroutine can read it.
package rope

import (
	"iter"
	"strings"
	"unicode/utf8"
)

const (
	// leafAtMost is how much text one leaf has when a text is read. Finding a line or a place reads one.
	leafAtMost = 16 << 10

	// joinedAtMost is how large two neighbors can be together to be copied into one leaf, so typing doesn't
	// leave a leaf for every letter.
	joinedAtMost = 1 << 10
)

// Rope is a text, in a balanced tree. The zero Rope is empty.
type Rope struct {
	// Comparing two with == would only say whether they're the same tree, so it doesn't compile.
	_    [0]func()
	root *node
}

type node struct {
	size, newlines int64
	height         int
	left, right    *node
	// text is a leaf's.
	text string
	// source is what all of it was taken from unchanged, starting at `at`, if there's such a text.
	source *Source
	at     int64
}

// New makes a rope of a text.
func New(text string) Rope {
	var b Builder
	b.Add(text)
	return b.Rope()
}

func leaf(text string, newlines int64, source *Source, at int64) *node {
	return &node{size: int64(len(text)), newlines: newlines, height: 1, text: text, source: source, at: at}
}

func countNewlines(text string) int64 {
	return int64(strings.Count(text, "\n"))
}

func branch(left, right *node) *node {
	made := &node{
		size: left.size + right.size, newlines: left.newlines + right.newlines,
		height: max(left.height, right.height) + 1, left: left, right: right,
	}
	if left.source != nil && left.source == right.source && left.at+left.size == right.at {
		made.source, made.at = left.source, left.at
	}
	return made
}

func balanced(left, right *node) *node {
	switch {
	case right.height > left.height+1:
		if right.left.height > right.right.height {
			return branch(branch(left, right.left.left), branch(right.left.right, right.right))
		}
		return branch(branch(left, right.left), right.right)
	case left.height > right.height+1:
		if left.right.height > left.left.height {
			return branch(branch(left.left, left.right.left), branch(left.right.right, right))
		}
		return branch(left.left, branch(left.right, right))
	default:
		return branch(left, right)
	}
}

func join(left, right *node) *node {
	switch {
	case left == nil:
		return right
	case right == nil:
		return left
	case left.height == 1 && right.height == 1 && left.size+right.size <= joinedAtMost:
		joined := leaf(left.text+right.text, left.newlines+right.newlines, nil, 0)
		if left.source != nil && left.source == right.source && left.at+left.size == right.at {
			joined.source, joined.at = left.source, left.at
		}
		return joined
	case left.height > right.height+1:
		return balanced(left.left, join(left.right, right))
	case right.height > left.height+1:
		return balanced(join(left, right.left), right.right)
	default:
		return branch(left, right)
	}
}

func split(n *node, at int64) (before, after *node) {
	switch {
	case n == nil || at <= 0:
		return nil, n
	case at >= n.size:
		return n, nil
	case n.height == 1:
		newlines := countNewlines(n.text[:at])
		return leaf(n.text[:at], newlines, n.source, n.at), leaf(n.text[at:], n.newlines-newlines, n.source, n.at+at)
	case at <= n.left.size:
		before, after = split(n.left, at)
		return before, join(after, n.right)
	default:
		before, after = split(n.right, at-n.left.size)
		return join(n.left, before), after
	}
}

func build(leaves []*node) *node {
	switch len(leaves) {
	case 0:
		return nil
	case 1:
		return leaves[0]
	default:
		half := len(leaves) / 2
		return branch(build(leaves[:half]), build(leaves[half:]))
	}
}

// Size is how many bytes the text has.
func (r Rope) Size() int64 {
	if r.root == nil {
		return 0
	}
	return r.root.size
}

// Newlines is how many the text has.
func (r Rope) Newlines() int64 {
	if r.root == nil {
		return 0
	}
	return r.root.newlines
}

// Slice is the text from start up to end, which have to be in it.
func (r Rope) Slice(start, end int64) Rope {
	_, rest := split(r.root, start)
	some, _ := split(rest, end-start)
	return Rope{root: some}
}

// Append is the text with another after it.
func (r Rope) Append(next Rope) Rope {
	return Rope{root: join(r.root, next.root)}
}

// Replace is the text with another in place of what's from start up to end.
func (r Rope) Replace(start, end int64, text Rope) Rope {
	before, rest := split(r.root, start)
	_, after := split(rest, end-start)
	return Rope{root: join(join(before, text.root), after)}
}

// String copies all of the text, unless it's in one piece.
func (r Rope) String() string {
	if r.root != nil && r.root.height == 1 {
		return r.root.text
	}
	var whole strings.Builder
	whole.Grow(int(r.Size()))
	for chunk := range r.Chunks() {
		whole.WriteString(chunk)
	}
	return whole.String()
}

// Chunks goes through the text in pieces, as they're held. In text that's UTF-8, none is cut inside a
// code point.
func (r Rope) Chunks() iter.Seq[string] {
	return func(yield func(string) bool) {
		r.root.chunks(yield)
	}
}

func (n *node) chunks(yield func(string) bool) bool {
	if n == nil {
		return true
	}
	if n.height == 1 {
		return yield(n.text)
	}
	return n.left.chunks(yield) && n.right.chunks(yield)
}

// find gives the leaf that has the byte at a place, and where in the leaf that is. The place has to be
// before the end.
func (r Rope) find(at int64) (n *node, inLeaf int64) {
	n = r.root
	for n.height > 1 {
		if at < n.left.size {
			n = n.left
		} else {
			at -= n.left.size
			n = n.right
		}
	}
	return n, at
}

// IsBoundary reports whether a place is between two code points, or at either end.
func (r Rope) IsBoundary(at int64) bool {
	if at < 0 || at >= r.Size() {
		return at == r.Size()
	}
	n, inLeaf := r.find(at)
	return utf8.RuneStart(n.text[inLeaf])
}

// Boundary is the nearest place at or before one that's between two code points.
func (r Rope) Boundary(at int64) int64 {
	for at > 0 && !r.IsBoundary(at) {
		at--
	}
	return at
}

// Line is how many newlines there are before a place.
func (r Rope) Line(at int64) int64 {
	if at >= r.Size() {
		return r.Newlines()
	}
	n, line := r.root, int64(0)
	for n.height > 1 {
		if at < n.left.size {
			n = n.left
		} else {
			at -= n.left.size
			line += n.left.newlines
			n = n.right
		}
	}
	return line + countNewlines(n.text[:max(at, 0)])
}

// LineStart is where a line starts, counted from 0, or the end when there are fewer.
func (r Rope) LineStart(line int64) int64 {
	if line <= 0 {
		return 0
	}
	if line > r.Newlines() {
		return r.Size()
	}
	n, start := r.root, int64(0)
	for n.height > 1 {
		if line <= n.left.newlines {
			n = n.left
		} else {
			line -= n.left.newlines
			start += n.left.size
			n = n.right
		}
	}
	at := 0
	for ; line > 0; line-- {
		at += strings.IndexByte(n.text[at:], '\n') + 1
	}
	return start + int64(at)
}

// Builder makes a rope of a text that comes in pieces, which can be cut anywhere.
type Builder struct {
	leaves []*node
	// left is the start of a code point whose rest is in the next piece.
	left string
}

// Add adds the next piece.
func (b *Builder) Add(text string) {
	if b.left != "" {
		text = b.left + text
		b.left = ""
	}
	for len(text) > 0 {
		end := min(leafAtMost, len(text))
		if end < len(text) {
			end = cut(text, end)
		} else if whole := cutUnfinished(text); whole < len(text) {
			b.left = text[whole:]
			if end = whole; end == 0 {
				return
			}
			text = text[:whole]
		}
		b.leaves = append(b.leaves, leaf(text[:end], countNewlines(text[:end]), nil, 0))
		text = text[end:]
	}
}

// cut is the nearest place at or before end where a code point starts. In bytes that aren't UTF-8, it's
// end when there's none close by.
func cut(text string, end int) int {
	for at := end; at > end-utf8.UTFMax; at-- {
		if utf8.RuneStart(text[at]) {
			return at
		}
	}
	return end
}

// cutUnfinished is where the last code point starts when only some of it is there, or else the end.
func cutUnfinished(text string) int {
	for at := len(text) - 1; at >= max(0, len(text)-utf8.UTFMax+1); at-- {
		if utf8.RuneStart(text[at]) {
			if !utf8.FullRuneInString(text[at:]) {
				return at
			}
			break
		}
	}
	return len(text)
}

// Rope is all that was added.
func (b *Builder) Rope() Rope {
	if b.left != "" {
		b.leaves = append(b.leaves, leaf(b.left, 0, nil, 0))
		b.left = ""
	}
	return Rope{root: build(b.leaves)}
}
