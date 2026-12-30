package rope

import (
	"crypto/sha256"
	"io"
)

// Equal reports whether two texts are the same. What they share isn't read.
func Equal(a, b Rope) bool {
	return a.Size() == b.Size() && SameStart(a, b) == a.Size()
}

// SameStart is how many bytes are the same from the start of two texts.
func SameStart(a, b Rope) int64 {
	return (&comparing{a: walk{rest: []*node{a.root}}, b: walk{rest: []*node{b.root}}}).run()
}

// SameEnd is how many are from their ends.
func SameEnd(a, b Rope) int64 {
	return (&comparing{a: walk{rest: []*node{a.root}, isBackward: true}, b: walk{rest: []*node{b.root}, isBackward: true}}).run()
}

// comparing goes through two texts side by side, passing over any part that both have at the same place.
type comparing struct {
	a, b walk
}

func (c *comparing) run() int64 {
	same := int64(0)
	for {
		if c.a.text == "" && c.b.text == "" {
			one, other := c.a.top(), c.b.top()
			switch {
			case one == nil || other == nil:
				return same
			case one == other:
				same += one.size
				c.a.pop()
				c.b.pop()
				continue
			case one.height > 1 && (one.size >= other.size || other.height == 1):
				c.a.open()
				continue
			case other.height > 1:
				c.b.open()
				continue
			}
		}
		if !c.a.fill() || !c.b.fill() {
			return same
		}
		count := min(len(c.a.text), len(c.b.text))
		one, other := c.a.take(count), c.b.take(count)
		if one != other {
			return same + int64(sameIn(one, other, c.a.isBackward))
		}
		same += int64(count)
	}
}

func sameIn(one, other string, isBackward bool) int {
	for i := range len(one) {
		at := i
		if isBackward {
			at = len(one) - 1 - i
		}
		if one[at] != other[at] {
			return i
		}
	}
	return len(one)
}

// walk is what's left of one text: the rest of a leaf, and then whole parts, of which the next is last.
type walk struct {
	text       string
	rest       []*node
	isBackward bool
}

func (w *walk) top() *node {
	if len(w.rest) == 0 {
		return nil
	}
	return w.rest[len(w.rest)-1]
}

func (w *walk) pop() {
	w.rest = w.rest[:len(w.rest)-1]
}

// open puts the halves of the next part in its place.
func (w *walk) open() {
	n := w.top()
	w.pop()
	if w.isBackward {
		w.rest = append(w.rest, n.left, n.right)
	} else {
		w.rest = append(w.rest, n.right, n.left)
	}
}

func (w *walk) fill() bool {
	for w.text == "" {
		n := w.top()
		if n == nil {
			return false
		}
		if n.height > 1 {
			w.open()
			continue
		}
		w.text = n.text
		w.pop()
	}
	return true
}

func (w *walk) take(count int) string {
	if w.isBackward {
		at := len(w.text) - count
		taken := w.text[at:]
		w.text = w.text[:at]
		return taken
	}
	taken := w.text[:count]
	w.text = w.text[count:]
	return taken
}

// Hash is the SHA-256 of the text.
func (r Rope) Hash() [sha256.Size]byte {
	hash := sha256.New()
	for chunk := range r.Chunks() {
		// A hash never fails.
		_, _ = io.WriteString(hash, chunk)
	}
	return [sha256.Size]byte(hash.Sum(nil))
}
