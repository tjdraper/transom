// Package merging compares texts by line, and merges two that were made from the same one, as §9 of
// the spec says.
package merging

import (
	"slices"
	"strings"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// lines is a text cut after each newline, with where each line starts, and where the text ends.
type lines struct {
	text   string
	starts []int
}

func linesOf(text string) lines {
	cut := lines{text: text, starts: make([]int, 0, strings.Count(text, "\n")+2)}
	for at := 0; at < len(text); {
		cut.starts = append(cut.starts, at)
		next := strings.IndexByte(text[at:], '\n')
		if next < 0 {
			break
		}
		at += next + 1
	}
	cut.starts = append(cut.starts, len(text))
	return cut
}

func (l lines) count() int {
	return len(l.starts) - 1
}

func (l lines) line(i int) string {
	return l.text[l.starts[i]:l.starts[i+1]]
}

func (l lines) between(start, end int) string {
	return l.text[l.starts[start]:l.starts[end]]
}

func (l lines) offset(line int) protocol.ByteOffset {
	return protocol.ByteOffset(l.starts[line])
}

// at is the line that starts at offset, which has to be where one does, or the text's end.
func (l lines) at(offset protocol.ByteOffset) int {
	line, _ := slices.BinarySearch(l.starts, int(offset))
	return min(line, l.count())
}

// hunk is lines of one text that another has in place of them.
type hunk struct {
	fromStart, fromEnd int
	toStart, toEnd     int
}

// searchesAtMost bounds the time and memory a comparison takes. Past it, the lines in question count
// as replaced, which is still right, and only less exact.
const searchesAtMost = 1000

type comparison struct {
	from, to []int
	// matches has the line of `to` that each line of `from` became, or -1.
	matches []int
}

// compare finds what changed. A block replaced by as many lines is that many hunks.
func compare(from, to lines) []hunk {
	return compareBetween(from, to, hunk{0, from.count(), 0, to.count()})
}

// compareBetween compares only some lines of each.
func compareBetween(from, to lines, some hunk) []hunk {
	c := comparison{from: make([]int, some.fromEnd-some.fromStart), to: make([]int, some.toEnd-some.toStart)}
	c.matches = make([]int, len(c.from))
	numbers := map[string]int{}
	number := func(line string) int {
		known, ok := numbers[line]
		if !ok {
			known = len(numbers)
			numbers[line] = known
		}
		return known
	}
	for i := range c.from {
		c.from[i], c.matches[i] = number(from.line(some.fromStart+i)), -1
	}
	for i := range c.to {
		c.to[i] = number(to.line(some.toStart + i))
	}
	c.match(0, len(c.from), 0, len(c.to))
	hunks := c.hunks()
	for i := range hunks {
		hunks[i].fromStart, hunks[i].fromEnd = hunks[i].fromStart+some.fromStart, hunks[i].fromEnd+some.fromStart
		hunks[i].toStart, hunks[i].toEnd = hunks[i].toStart+some.toStart, hunks[i].toEnd+some.toStart
	}
	return hunks
}

func (c *comparison) hunks() []hunk {
	var hunks []hunk
	add := func(found hunk) {
		size := found.fromEnd - found.fromStart
		if size == 0 && found.toStart == found.toEnd {
			return
		}
		if size != found.toEnd-found.toStart {
			hunks = append(hunks, found)
			return
		}
		for i := range size {
			hunks = append(hunks, hunk{found.fromStart + i, found.fromStart + i + 1, found.toStart + i, found.toStart + i + 1})
		}
	}
	fromStart, toStart := 0, 0
	for i, match := range c.matches {
		if match < 0 {
			continue
		}
		add(hunk{fromStart, i, toStart, match})
		fromStart, toStart = i+1, match+1
	}
	add(hunk{fromStart, len(c.from), toStart, len(c.to)})
	return hunks
}

// match goes by the lines that are in each part exactly once, which people see as the same line, and
// searches only where there are none.
func (c *comparison) match(fromStart, fromEnd, toStart, toEnd int) {
	for fromStart < fromEnd && toStart < toEnd && c.from[fromStart] == c.to[toStart] {
		c.matches[fromStart] = toStart
		fromStart, toStart = fromStart+1, toStart+1
	}
	for fromStart < fromEnd && toStart < toEnd && c.from[fromEnd-1] == c.to[toEnd-1] {
		fromEnd, toEnd = fromEnd-1, toEnd-1
		c.matches[fromEnd] = toEnd
	}
	if fromStart == fromEnd || toStart == toEnd {
		return
	}
	anchors := c.anchors(fromStart, fromEnd, toStart, toEnd)
	if len(anchors) == 0 {
		c.search(fromStart, fromEnd, toStart, toEnd)
		return
	}
	for _, anchor := range anchors {
		c.match(fromStart, anchor[0], toStart, anchor[1])
		c.matches[anchor[0]] = anchor[1]
		fromStart, toStart = anchor[0]+1, anchor[1]+1
	}
	c.match(fromStart, fromEnd, toStart, toEnd)
}

// anchors are the most lines that are in both parts once, and in the same order.
func (c *comparison) anchors(fromStart, fromEnd, toStart, toEnd int) [][2]int {
	type seen struct{ inFrom, inTo, at int }
	found := map[int]*seen{}
	for i := toStart; i < toEnd; i++ {
		line := found[c.to[i]]
		if line == nil {
			line = &seen{}
			found[c.to[i]] = line
		}
		line.inTo++
		line.at = i
	}
	for i := fromStart; i < fromEnd; i++ {
		if line := found[c.from[i]]; line != nil {
			line.inFrom++
		}
	}
	type link struct {
		pair   [2]int
		before *link
	}
	// The longest rising run, by patience sorting.
	var piles []*link
	for i := fromStart; i < fromEnd; i++ {
		line := found[c.from[i]]
		if line == nil || line.inFrom != 1 || line.inTo != 1 {
			continue
		}
		pile, _ := slices.BinarySearchFunc(piles, line.at, func(top *link, at int) int { return top.pair[1] - at })
		added := &link{pair: [2]int{i, line.at}}
		if pile > 0 {
			added.before = piles[pile-1]
		}
		if pile == len(piles) {
			piles = append(piles, added)
		} else {
			piles[pile] = added
		}
	}
	if len(piles) == 0 {
		return nil
	}
	var anchors [][2]int
	for at := piles[len(piles)-1]; at != nil; at = at.before {
		anchors = append(anchors, at.pair)
	}
	slices.Reverse(anchors)
	return anchors
}

// search is Myers' algorithm, which finds the fewest lines to add and delete.
func (c *comparison) search(fromStart, fromEnd, toStart, toEnd int) {
	from, to := c.from[fromStart:fromEnd], c.to[toStart:toEnd]
	most := min(len(from)+len(to), searchesAtMost)
	// furthest[most+k] is how far into `from` the path on diagonal k has come.
	furthest := make([]int, 2*most+2)
	var trace [][]int
	for depth := 0; depth <= most; depth++ {
		// Only the diagonals this depth reads.
		trace = append(trace, slices.Clone(furthest[max(0, most-depth-1):min(len(furthest), most+depth+2)]))
		for k := -depth; k <= depth; k += 2 {
			x := 0
			if depth > 0 {
				if k == -depth || (k != depth && furthest[most+k-1] < furthest[most+k+1]) {
					x = furthest[most+k+1]
				} else {
					x = furthest[most+k-1] + 1
				}
			}
			y := x - k
			for x < len(from) && y < len(to) && from[x] == to[y] {
				x, y = x+1, y+1
			}
			furthest[most+k] = x
			if x >= len(from) && y >= len(to) {
				c.retrace(trace, most, fromStart, toStart, len(from), len(to))
				return
			}
		}
	}
}

func (c *comparison) retrace(trace [][]int, most, fromStart, toStart, x, y int) {
	for depth := len(trace) - 1; depth > 0; depth-- {
		first := max(0, most-depth-1)
		before := func(k int) int { return trace[depth][most+k-first] }
		k := x - y
		previous := k - 1
		if k == -depth || (k != depth && before(k-1) < before(k+1)) {
			previous = k + 1
		}
		beforeX := before(previous)
		beforeY := beforeX - previous
		for x > beforeX && y > beforeY && x > 0 && y > 0 {
			x, y = x-1, y-1
			c.matches[fromStart+x] = toStart + y
		}
		x, y = beforeX, beforeY
	}
	for x > 0 && y > 0 {
		x, y = x-1, y-1
		c.matches[fromStart+x] = toStart + y
	}
}
