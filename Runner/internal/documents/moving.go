package documents

import (
	"context"
	"path/filepath"
	"strings"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/spelling"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

// Move has the documents of a file, or of everything in a folder, follow it to its new path. move does
// the moving, and answer is called after it.
func (c *Client) Move(ctx context.Context, asked protocol.FromTo, move func() *protocol.Error, answer Answer[protocol.Empty]) {
	s := c.store
	if s.IsTaken(ctx, asked.To) {
		answer(protocol.Empty{}, protocol.AlreadyExists())
		return
	}
	// A link is moved itself, and its document is the file's that it leads to.
	from := whereMissing(filepath.Clean(asked.From))
	if spelled := spelledFile(filepath.Clean(asked.From)); strings.EqualFold(spelled, from) {
		from = spelled
	}
	s.mu.Lock()
	var moved []*document
	for path, document := range s.byPath {
		if watching.IsWithin(from, path) {
			moved = append(moved, document)
		}
	}
	s.mu.Unlock()
	locked := lockAll(moved)
	defer s.tellOfList()
	defer s.releaseAll(locked)
	if refusal := move(); refusal != nil {
		answer(protocol.Empty{}, refusal)
		return
	}
	to, err := spelling.Of(filepath.Clean(asked.To))
	if err != nil {
		to = whereMissing(filepath.Clean(asked.To))
	}
	var steps []step
	for _, d := range locked {
		path := to + strings.TrimPrefix(d.image.Path, from)
		if d.isForgotten || !watching.IsWithin(from, d.image.Path) || !s.relocate(d, path) {
			// The file there has a document of its own, which takes the text as a change on disk.
			continue
		}
		next := d.image.draft()
		next.Path = path
		steps = append(steps, step{document: d, draft: next})
	}
	if err := s.commit(steps, nil); err != nil {
		// The files are where they are now. The journal has the old paths until the next change, and a
		// renamed file is found by its number.
		s.log.Error("new paths couldn't be kept", "error", err)
		for _, step := range steps {
			s.keeping.Lock()
			step.document.image, step.document.isKept = step.draft.image, false
			s.keeping.Unlock()
		}
	}
	answer(protocol.Empty{}, nil)
	for _, step := range steps {
		step.document.tell(nil, step.document.image.Version, nil, c.device())
	}
}
