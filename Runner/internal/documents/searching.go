package documents

import (
	"slices"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/rope"
	"github.com/tjdraper/transom/Runner/internal/textencoding"
)

// Edited is a file's text with its unsaved edits.
type Edited struct {
	Path       string
	DocumentID string
	Version    protocol.Version
	Text       rope.Rope
}

// Edited gives the files with unsaved edits whose paths are wanted.
func (s *Store) Edited(isWanted func(path string) bool) []Edited {
	var edited []Edited
	s.eachImage(func(i *image) {
		if isListed(i) && !i.IsScratch && i.HasText && isWanted(i.Path) {
			edited = append(edited, Edited{Path: i.Path, DocumentID: i.ID, Version: i.Version, Text: i.Text})
		}
	})
	return edited
}

// Encoding is how a document's file is read.
type Encoding struct {
	Name string
	// IsChosen is whether a person chose it. Otherwise it's only right for one revision.
	IsChosen bool
	Revision string
}

// Encodings gives how files are read when their bytes may suggest something else, by their paths.
func (s *Store) Encodings(isWanted func(path string) bool) map[string]Encoding {
	encodings := map[string]Encoding{}
	s.eachImage(func(i *image) {
		if (i.IsChosen || i.FileEncoding != textencoding.UTF8) && i.FileEncoding != "" && isWanted(i.Path) {
			encodings[i.Path] = Encoding{Name: i.FileEncoding, IsChosen: i.IsChosen, Revision: i.Revision}
		}
	})
	return encodings
}

// RevisionOf is the revision of a file's text, given that of its bytes. The same bytes are another text
// in another encoding, and changes made to one mustn't be made to the other.
func RevisionOf(revision, encoding string) string {
	if encoding == textencoding.UTF8 {
		return revision
	}
	return revision + "." + encoding
}

// Recent gives the paths of the files that were opened, the last first.
func (s *Store) Recent(isWanted func(path string) bool) []string {
	type opened struct {
		path string
		at   time.Time
	}
	var recent []opened
	s.eachImage(func(i *image) {
		if !i.OpenedAt.IsZero() && !i.IsMissing && isWanted(i.Path) {
			recent = append(recent, opened{path: i.Path, at: i.OpenedAt})
		}
	})
	slices.SortFunc(recent, func(a, b opened) int { return b.at.Compare(a.at) })
	paths := make([]string, len(recent))
	for i, one := range recent {
		paths[i] = one.path
	}
	return paths
}

// eachImage goes through every document. look mustn't change the image, or keep it.
func (s *Store) eachImage(look func(*image)) {
	s.keeping.Lock()
	defer s.keeping.Unlock()
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, document := range s.byID {
		look(&document.image)
	}
}

// noteOpened needs the document's lock.
func (s *Store) noteOpened(d *document) {
	next := d.image.draft()
	next.OpenedAt, next.isMinor = time.Now().UTC(), true
	if refusal := s.keep(d, next); refusal != nil {
		s.log.Warn("when a file was opened couldn't be kept")
	}
}
