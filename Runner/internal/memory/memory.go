// Package memory says how much memory this computer has.
package memory

const (
	// The rest of the computer keeps a quarter of its memory, within these.
	leftAtLeast = 512 << 20
	leftAtMost  = 4 << 30
)

// Room is how much of a computer's memory open files can take together, which leaves enough for
// everything else.
func Room(total int64) int64 {
	// A very small computer still opens files, or it would be of no use at all.
	return max(total/4, total-min(max(total/4, leftAtLeast), leftAtMost))
}
