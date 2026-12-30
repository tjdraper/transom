package documents

import (
	"math"
	"runtime/debug"

	"github.com/tjdraper/transom/Runner/internal/memory"
)

const (
	// smallAtMost is how large a document is that's small.
	smallAtMost = 1 << 20

	// uncollectedAtMost is about how much garbage there can be before it's collected.
	uncollectedAtMost = 256 << 20
)

// mostFor is the largest file that a document can take, going by how much memory the computer has and
// what the other documents take. A client on the same computer holds the text too.
func (s *Store) mostFor(d *document, isLocal bool) int64 {
	if s.memory == 0 {
		return math.MaxInt64
	}
	copies := int64(1)
	if isLocal {
		copies = 2
	}
	// What a text needs besides its own bytes is about a tenth of them. A small file is never refused.
	return max(smallAtMost, memory.Room(s.memory)/copies/11*10-s.held(d))
}

// held is how much text the documents have, apart from one.
func (s *Store) held(except *document) int64 {
	s.keeping.Lock()
	defer s.keeping.Unlock()
	s.mu.Lock()
	defer s.mu.Unlock()
	size := int64(0)
	for _, document := range s.byID {
		if document != except {
			size += document.image.Text.Size()
		}
	}
	return size
}

// changedSize goes after a large text was read or let go of. Go lets garbage grow to as much as what's
// in use, which with a large file would take its size once more.
func (s *Store) changedSize(isSmaller bool) {
	const usual = 100
	percent := usual
	if held := s.held(nil); held > uncollectedAtMost {
		percent = max(2, int(usual*uncollectedAtMost/held))
	}
	debug.SetGCPercent(percent)
	if isSmaller {
		s.late.Go(debug.FreeOSMemory)
	}
}
