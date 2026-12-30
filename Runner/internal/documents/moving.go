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
	from := itself(asked.From)
	locked := lockAll(s.within(from))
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

// itself is the real path of something that may be a link, whose document is the file's it leads to.
func itself(path string) string {
	path = filepath.Clean(path)
	resolved := whereMissing(path)
	if spelled := spelledFile(path); strings.EqualFold(spelled, resolved) {
		return spelled
	}
	return resolved
}

// within gives the documents of a file, or of everything in a folder.
func (s *Store) within(path string) []*document {
	s.mu.Lock()
	defer s.mu.Unlock()
	var found []*document
	for at, document := range s.byPath {
		if watching.IsWithin(path, at) {
			found = append(found, document)
		}
	}
	return found
}

// WithoutEdits runs change, which replaces or removes what's at path, unless that would lose unsaved
// edits. Nobody can make any while it runs.
func (s *Store) WithoutEdits(path string, change func() *protocol.Error) *protocol.Error {
	path = itself(path)
	locked := lockAll(s.within(path))
	defer s.releaseAll(locked)
	for _, d := range locked {
		if !d.isForgotten && watching.IsWithin(path, d.image.Path) && d.image.hasSomethingToLose() {
			return protocol.HasUnsavedEdits()
		}
	}
	return change()
}

// HasEdits reports whether a file, or anything in a folder, has unsaved edits.
func (s *Store) HasEdits(path string) bool {
	path = itself(path)
	return len(s.Unsaved(func(at string) bool { return watching.IsWithin(path, at) })) > 0
}
