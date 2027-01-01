package documents

import (
	"context"
	"errors"
	"io/fs"
	"os"
	"slices"

	"github.com/tjdraper/transom/Runner/internal/files"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/rope"
	"github.com/tjdraper/transom/Runner/internal/saving"
	"github.com/tjdraper/transom/Runner/internal/textencoding"
)

// SaveAs writes a document to another path, and has it be that file's from then on. The file it had stays
// as it was last saved. Until the new one is written, the document is as it was.
func (c *Client) SaveAs(ctx context.Context, asked protocol.SaveDocumentAs, answer Answer[protocol.Empty]) {
	s := c.store
	d, _, refusal := c.take(asked.DocumentID)
	if refusal != nil {
		answer(protocol.Empty{}, refusal)
		return
	}
	s.release(d)
	path, isThere, refusal := s.locate(ctx, asked.Path)
	if refusal != nil {
		answer(protocol.Empty{}, refusal)
		return
	}
	if s.isForScratch(path) {
		answer(protocol.Empty{}, protocol.InvalidParams())
		return
	}
	locked, other := s.lockWithWhatIsAt(d, path)
	defer s.tellOfList()
	defer s.releaseAll(locked)
	if refusal := s.saveAs(ctx, d, other, path, isThere, asked); refusal != nil {
		answer(protocol.Empty{}, refusal)
		return
	}
	answer(protocol.Empty{}, nil)
	d.tell(nil, d.image.Version, nil, c.device())
}

// lockWithWhatIsAt locks a document, and the one of the file at a path, if there is one.
func (s *Store) lockWithWhatIsAt(d *document, path string) (locked []*document, other *document) {
	at := func() *document {
		s.mu.Lock()
		defer s.mu.Unlock()
		return s.byPath[path]
	}
	for {
		other = at()
		locked = []*document{d}
		if other != nil {
			locked = append(locked, other)
		}
		locked = lockAll(locked)
		if at() == other {
			return locked, other
		}
		s.releaseAll(locked)
	}
}

// saveAs needs the locks of both documents.
func (s *Store) saveAs(
	ctx context.Context, d, other *document, path string, isThere bool, asked protocol.SaveDocumentAs,
) *protocol.Error {
	if d.isForgotten {
		return noDocument()
	}
	if refusal := s.finishWriting(ctx, d); refusal != nil {
		return refusal
	}
	switch {
	case !d.image.HasText:
		return noDocument()
	case asked.Version != d.image.Version:
		return protocol.OutOfDate()
	case len(d.image.Conflicts) > 0:
		return protocol.HasConflicts()
	case other == d, isThere && asked.Replace == "":
		return protocol.AlreadyExists()
	case other != nil && (len(other.followers) > 0 || other.image.hasSomethingToLose()):
		return protocol.IsOpen()
	}
	data, offset, fits := textencoding.Encode(d.image.Text, d.image.Encoding)
	if !fits {
		return protocol.CannotEncode(offset)
	}
	if refusal := s.access.Reach(ctx, path); refusal != nil {
		return refusal
	}

	// Whoever opens the path meanwhile waits for this, and finds the document there.
	s.hold(path, d)
	written, err := s.writeAs(ctx, d, path, isThere, asked.Replace, data)
	if err != nil {
		s.hold(path, other)
		if errors.Is(err, saving.ErrChanged) || errors.Is(err, fs.ErrNotExist) && isThere {
			return protocol.OutOfDate()
		}
		s.log.Warn("a file couldn't be saved as another", "error", withoutPath(err))
		return s.access.WriteRefusal(path, err)
	}
	if refusal := s.settleAt(d, other, path, written); refusal != nil {
		s.hold(path, other)
		return refusal
	}
	return nil
}

// hold gives a path to a document, or to none.
func (s *Store) hold(path string, d *document) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if d == nil {
		delete(s.byPath, path)
		return
	}
	s.byPath[path] = d
}

// writeAs replaces a file only when it's the very one that a person chose to replace.
func (s *Store) writeAs(
	ctx context.Context, d *document, path string, isThere bool, chosen string, data rope.Rope,
) (saving.Identity, error) {
	claim := func(partial string) { s.claim(d, partial) }
	if !isThere {
		return saving.Make(path, data, claim) //nolint:wrapcheck // WriteRefusal reads it.
	}
	info, err := os.Lstat(path)
	if err != nil {
		return saving.Identity{}, err //nolint:wrapcheck // The same.
	}
	if files.RevisionOf(info) != chosen {
		return saving.Identity{}, saving.ErrChanged
	}
	asRead := saving.IdentityOf(info)
	if !s.inPlace(ctx)(path) {
		written, old, err := saving.Replace(path, data, asRead, claim)
		if old != nil {
			_ = old.Close()
		}
		if !errors.Is(err, saving.ErrInPlace) {
			return written, err //nolint:wrapcheck // The same.
		}
	}
	// If this is cut off, what's lost is a text that a person chose to replace. The document still has its own.
	replaced, _, err := readWhole(path, nil)
	if err != nil {
		return saving.Identity{}, err
	}
	return saving.InPlace(path, replaced, data, asRead) //nolint:wrapcheck // The same.
}

// settleAt has a document be the file's that was just written with its text.
func (s *Store) settleAt(d, other *document, path string, written saving.Identity) *protocol.Error {
	before := d.image.Path
	var forgotten []string
	if other != nil {
		forgotten = append(forgotten, other.image.ID)
	}
	if refusal := s.wrote(d, path, written, forgotten...); refusal != nil {
		return refusal
	}
	s.mu.Lock()
	if other != nil {
		other.isForgotten = true
		delete(s.byID, other.image.ID)
	}
	if s.byPath[before] == d {
		delete(s.byPath, before)
	}
	s.mu.Unlock()
	if d.unwatch != nil {
		go s.followAgain(d, path)
	}
	s.leaveGroups(d.image.ID)
	return nil
}

// leaveGroups keeps a change of many files from being undone in the file a document was saved as, since
// it's the one before that was changed.
func (s *Store) leaveGroups(id string) {
	s.keeping.Lock()
	groups := s.groups
	s.keeping.Unlock()
	for _, g := range groups {
		isIn := func(file groupFile) bool { return file.DocumentID == id }
		if !slices.ContainsFunc(g.Files, isIn) {
			continue
		}
		g.Files = slices.Clone(g.Files)
		for i := range g.Files {
			if isIn(g.Files[i]) {
				g.Files[i].DocumentID = ""
			}
		}
		if err := s.commit(nil, nil, g); err != nil {
			s.log.Warn("a change of many files couldn't be kept from being undone")
		}
	}
}
