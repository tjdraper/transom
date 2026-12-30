// Package merging compares texts by line, and merges two that were made from the same one, as §9 of
// the spec says.
package merging

import (
	"slices"
	"strings"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/rope"
)

// lines is a text cut after each newline.
type lines struct {
	text rope.Rope
}

func (l lines) count() int {
	size := l.text.Size()
	count := int(l.text.Newlines())
	if size > 0 && l.text.LineStart(int64(count)) < size {
		count++
	}
	return count
}

func (l lines) between(start, end int) rope.Rope {
	return l.text.Slice(int64(l.offset(start)), int64(l.offset(end)))
}

func (l lines) offset(line int) protocol.ByteOffset {
	return protocol.ByteOffset(l.text.LineStart(int64(line)))
}

// at is the line that starts at offset, or the one after it when none does.
func (l lines) at(offset protocol.ByteOffset) int {
	line := l.text.Line(int64(offset))
	if l.text.LineStart(line) < int64(offset) {
		line++
	}
	return min(int(line), l.count())
}

// each goes through the lines from start up to end.
func (l lines) each(start, end int, take func(i int, line string)) {
	i, begun := 0, ""
	for chunk := range l.between(start, end).Chunks() {
		for chunk != "" {
			next := strings.IndexByte(chunk, '\n') + 1
			if next == 0 {
				begun += chunk
				break
			}
			take(i, begun+chunk[:next])
			chunk, begun = chunk[next:], ""
			i++
		}
	}
	if begun != "" {
		take(i, begun)
	}
}

// sameStart is how many lines are the same from the start of both.
func sameStart(from, to rope.Rope) int {
	same := rope.SameStart(from, to)
	if same == from.Size() && same == to.Size() {
		return lines{from}.count()
	}
	return int(from.Line(same))
}

// sameEnd is how many are from the end of both.
func sameEnd(from, to rope.Rope) int {
	same := rope.SameEnd(from, to)
	start, other := from.Size()-same, to.Size()-same
	isStart := func(text rope.Rope, at int64) bool { return text.LineStart(text.Line(at)) == at }
	if !isStart(from, start) || !isStart(to, other) {
		// The rest of a line whose start differs.
		start = from.LineStart(from.Line(start) + 1)
	}
	return lines{from}.count() - lines{from}.at(protocol.ByteOffset(start))
}

// hunk is lines of one text that another has in place of them.
type hunk struct {
	fromStart, fromEnd int
	toStart, toEnd     int
}

// searchesAtMost bounds the time and memory a comparison takes. Past it, the lines in question count
// as replaced, which is still right, and only less exact.
const searchesAtMost = 1000

// linesAtOnce is how many lines of each text are compared together, since a comparison takes many times
// the memory that its lines do. Lines that moved further than that count as replaced too.
const linesAtOnce = 100_000

// hunksApart is how many changes stay one for each line, so that a conflict is no larger than it has to
// be. Past it, those that touch are joined where that makes no conflict larger.
const hunksApart = 100_000

type comparison struct {
	from, to []int
	// seen is where each line was seen, by its number. It's empty between uses.
	seen []seen
	// matches has the line of `to` that each line of `from` became, or -1.
	matches []int
}

// compare finds what changed. A block replaced by as many lines is that many hunks.
func compare(from, to lines) []hunk {
	return compareBetween(from, to, hunk{0, from.count(), 0, to.count()})
}

// joinTouching makes one hunk of those that touch, when there are very many and canJoin has no objection.
func joinTouching(hunks []hunk, canJoin func(joined hunk) bool) []hunk {
	if len(hunks) <= hunksApart {
		return hunks
	}
	fewer := hunks[:0:0]
	for _, next := range hunks {
		if last := len(fewer) - 1; last >= 0 && fewer[last].fromEnd == next.fromStart && fewer[last].toEnd == next.toStart {
			if both := joined(fewer[last], next); canJoin(both) {
				fewer[last] = both
				continue
			}
		}
		fewer = append(fewer, next)
	}
	return fewer
}

// compareBetween compares only some lines of each. Those that are the same at either end are passed over
// first, so most changes to a large text read little of it.
func compareBetween(from, to lines, some hunk) []hunk {
	old, text := from.between(some.fromStart, some.fromEnd), to.between(some.toStart, some.toEnd)
	start := sameStart(old, text)
	some.fromStart, some.toStart = some.fromStart+start, some.toStart+start
	end := sameEnd(from.between(some.fromStart, some.fromEnd), to.between(some.toStart, some.toEnd))
	some.fromEnd, some.toEnd = some.fromEnd-end, some.toEnd-end
	return compareInWindows(from, to, some, linesAtOnce)
}

// compareInWindows goes through the lines so many at a time. Each time, it starts over after the last line
// that both have.
func compareInWindows(from, to lines, some hunk, size int) []hunk {
	var hunks []hunk
	for some.fromStart < some.fromEnd || some.toStart < some.toEnd {
		window := some
		window.fromEnd, window.toEnd = min(some.fromEnd, some.fromStart+size), min(some.toEnd, some.toStart+size)
		found := compareWindow(from, to, window)
		isLast := window.fromEnd == some.fromEnd && window.toEnd == some.toEnd
		if last := len(found) - 1; !isLast && last >= 0 {
			// What comes after the last line that both have can go on in the next window.
			end := found[last]
			for last > 0 && found[last-1].fromEnd == end.fromStart && found[last-1].toEnd == end.toStart {
				last--
				end = found[last]
			}
			isAtEnd := found[len(found)-1].fromEnd == window.fromEnd && found[len(found)-1].toEnd == window.toEnd
			if isAtEnd && (end.fromStart > some.fromStart || end.toStart > some.toStart) {
				window.fromEnd, window.toEnd = end.fromStart, end.toStart
				found = found[:last]
			}
		}
		hunks = append(hunks, found...)
		some.fromStart, some.toStart = window.fromEnd, window.toEnd
	}
	return hunks
}

func compareWindow(from, to lines, some hunk) []hunk {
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
	from.each(some.fromStart, some.fromEnd, func(i int, line string) { c.from[i], c.matches[i] = number(line), -1 })
	to.each(some.toStart, some.toEnd, func(i int, line string) { c.to[i] = number(line) })
	c.seen = make([]seen, len(numbers))
	numbers = nil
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

// seen is how often a line is in each part, and where in the second.
type seen struct {
	inFrom, inTo bool
	isRepeated   bool
	at           int
}

// anchors are the most lines that are in both parts once, and in the same order.
func (c *comparison) anchors(fromStart, fromEnd, toStart, toEnd int) [][2]int {
	defer func() {
		for _, line := range c.from[fromStart:fromEnd] {
			c.seen[line] = seen{}
		}
		for _, line := range c.to[toStart:toEnd] {
			c.seen[line] = seen{}
		}
	}()
	for i := toStart; i < toEnd; i++ {
		line := &c.seen[c.to[i]]
		line.isRepeated = line.isRepeated || line.inTo
		line.inTo, line.at = true, i
	}
	for i := fromStart; i < fromEnd; i++ {
		line := &c.seen[c.from[i]]
		line.isRepeated = line.isRepeated || line.inFrom
		line.inFrom = true
	}
	type link struct {
		pair   [2]int
		before *link
	}
	// The longest rising run, by patience sorting.
	var piles []*link
	for i := fromStart; i < fromEnd; i++ {
		line := c.seen[c.from[i]]
		if !line.inTo || line.isRepeated {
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
