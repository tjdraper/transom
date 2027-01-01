package documents

import (
	"context"
	"path/filepath"
	"strconv"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/textencoding"
)

// isForScratch reports whether a path is one that only a scratch file has.
func (s *Store) isForScratch(path string) bool {
	return filepath.Dir(path) == s.scratches
}

// MakeScratch makes an empty document that's in no file, and answers with its path.
func (c *Client) MakeScratch(_ context.Context, answer Answer[protocol.Path]) {
	s := c.store
	defer s.tellOfList()
	d := s.addScratch()
	defer s.release(d)
	next := d.image.draft()
	next.Version, next.Highest = 1, 1
	next.HasText, next.IsUnsaved, next.IsMissing, next.HasUnknownHash, next.isWhole = true, true, true, true, true
	next.Encoding, next.FileEncoding = textencoding.UTF8, textencoding.UTF8
	next.ChangedAt = time.Now().UTC()
	// Without a version, release forgets it.
	if refusal := s.keep(d, next); refusal != nil {
		answer(protocol.Path{}, refusal)
		return
	}
	answer(protocol.Path{Path: d.image.Path}, nil)
}

// addScratch gives a new document the first name that's free, and locks it.
func (s *Store) addScratch() *document {
	s.mu.Lock()
	defer s.mu.Unlock()
	path := ""
	for number := 1; path == "" || s.byPath[path] != nil; number++ {
		path = filepath.Join(s.scratches, "Scratch "+strconv.Itoa(number))
	}
	d := newDocument(image{details: details{ID: newID(), Path: path, IsScratch: true}})
	// Nobody else knows of it yet, so this can't wait.
	d.mu.Lock()
	s.byID[d.image.ID], s.byPath[path] = d, d
	return d
}

// DeleteScratch throws a scratch file away, which only a person asks for.
func (c *Client) DeleteScratch(asked protocol.DeleteScratch, answer Answer[protocol.Empty]) {
	s := c.store
	d, _, refusal := c.take(asked.DocumentID)
	if refusal != nil {
		answer(protocol.Empty{}, refusal)
		return
	}
	defer s.tellOfList()
	defer s.release(d)
	switch {
	case !d.image.IsScratch:
		refusal = protocol.InvalidParams()
	case len(d.followers) > 0:
		refusal = protocol.IsOpen()
	case asked.Version != d.image.Version:
		refusal = protocol.OutOfDate()
	default:
		s.drop(d)
	}
	answer(protocol.Empty{}, refusal)
}

// dropIfEmptyScratch is for when somebody has closed a document. It needs the document's lock.
func (s *Store) dropIfEmptyScratch(d *document) {
	if !d.image.IsScratch || len(d.followers) > 0 || !d.image.HasText || d.image.Text.Size() > 0 || len(d.image.Conflicts) > 0 {
		return
	}
	s.drop(d)
}

// drop forgets a document and its text. It needs the document's lock.
func (s *Store) drop(d *document) {
	// The journal can be written afresh along with this, and mustn't have it then.
	s.forget(d)
	if err := s.commit(nil, []string{d.image.ID}); err != nil {
		s.log.Warn("a scratch file that was thrown away may come back")
	}
	if from := d.image.source; from != nil && from.copied != nil {
		s.removeCopies([]string{from.copied.name})
	}
	s.isListStale.Store(true)
}
