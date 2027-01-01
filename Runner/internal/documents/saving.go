package documents

import (
	"context"
	"encoding/json"
	"errors"
	"io/fs"
	"os"
	"path/filepath"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/files"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/rope"
	"github.com/tjdraper/transom/Runner/internal/saving"
	"github.com/tjdraper/transom/Runner/internal/textencoding"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

// Save writes documents to their files. One failing doesn't stop the others.
func (c *Client) Save(ctx context.Context, asked protocol.SaveDocuments, answer Answer[protocol.SaveDocumentsResult]) {
	s := c.store
	refusals := make([]*protocol.Error, len(asked.Documents))
	saved := make([]*document, len(asked.Documents))
	followed := make([]*following, len(asked.Documents))
	isInPlace := s.inPlace(ctx)
	for i, about := range asked.Documents {
		d, f, refusal := c.take(about.DocumentID)
		if refusal != nil {
			refusals[i] = refusal
			continue
		}
		saved[i], followed[i] = d, f
		hadConflicts := len(d.image.Conflicts) > 0
		refusal = s.refresh(ctx, d)
		switch {
		case refusal != nil:
		case len(d.image.Conflicts) > 0 && hadConflicts && about.Version == d.image.Version:
			refusal = protocol.HasConflicts()
		case about.Version != d.image.Version || len(d.image.Conflicts) > 0 || about.IfPresent && d.image.IsMissing:
			refusal = protocol.OutOfDate()
		default:
			refusal = s.save(ctx, d, isInPlace, c.device(), f)
		}
		refusals[i] = refusal
		s.release(d)
	}

	// The states are all from one moment, which is the answer's place among everything else a client
	// hears of these documents.
	var locked []*document
	for _, d := range saved {
		if d != nil {
			locked = append(locked, d)
		}
	}
	locked = lockAll(locked)
	room := roomInMessage()
	result := protocol.SaveDocumentsResult{Documents: []protocol.SavedDocument{}}
	for i, refusal := range refusals {
		outcome := protocol.SavedDocument{Error: refusal}
		if refusal == nil {
			state := saved[i].state(followed[i], room)
			outcome.State = &state
		}
		result.Documents = append(result.Documents, outcome)
	}
	answer(result, nil)
	s.releaseAll(locked)
	s.tellOfList()
}

// save writes a document that was just brought up to date, and tells everyone but except. It needs the
// document's lock.
func (s *Store) save(ctx context.Context, d *document, isInPlace func(string) bool, by protocol.Source, except *following) *protocol.Error {
	image := &d.image
	if !image.HasText {
		return noDocument()
	}
	if image.IsScratch {
		return protocol.IsScratch()
	}
	if !image.isUnsaved() && !image.IsMissing {
		return nil
	}
	data, offset, fits := textencoding.Encode(image.Text, image.Encoding)
	if !fits {
		return protocol.CannotEncode(offset)
	}
	if refusal := s.access.Reach(ctx, image.Path); refusal != nil {
		return refusal
	}
	written, err := s.write(d, data, isInPlace)
	if errors.Is(err, saving.ErrChanged) {
		if refusal := s.refresh(ctx, d); refusal != nil {
			return refusal
		}
		return protocol.OutOfDate()
	}
	if err != nil {
		s.log.Warn("a file couldn't be saved", "error", withoutPath(err))
		return s.access.WriteRefusal(image.Path, err)
	}
	if refusal := s.wrote(d, image.Path, written); refusal != nil {
		return refusal
	}
	d.tell(except, d.image.Version, nil, by)
	return nil
}

// wrote is for a file that has the document's text now, which is the document's from then on. The documents
// that are forgotten had its place.
func (s *Store) wrote(d *document, path string, written saving.Identity, forgotten ...string) *protocol.Error {
	next := d.image.draft()
	next.Path = path
	for _, kind := range []string{saved, stopWriting} {
		if next.do(operation{Kind: kind}) != nil {
			return protocol.Failed()
		}
	}
	next.HasBase, next.IsUnsaved, next.IsMissing, next.IsScratch, next.Partial = true, false, false, false, ""
	next.FileEncoding, next.Identity, next.Revision, next.HasSeveralNames = next.Encoding, written, "", false
	// Another program can have written to it since, which having no revision brings to light.
	if info, err := os.Lstat(next.Path); err == nil && saving.IdentityOf(info) == written {
		next.Revision, next.HasSeveralNames = files.RevisionOf(info), saving.HasSeveralNames(info)
	}
	if refusal := s.keep(d, next, forgotten...); refusal != nil {
		return refusal
	}
	d.isWritable = true
	return nil
}

// claim remembers a file that a save is about to make beside another.
func (s *Store) claim(d *document, partial string) {
	next := d.image.draft()
	next.Partial, next.isMinor = partial, true
	// Without it, a runner killed in the next moment leaves a file behind, and nothing worse.
	_ = s.keep(d, next)
}

func (s *Store) write(d *document, data rope.Rope, isInPlace func(string) bool) (saving.Identity, error) {
	path := d.image.Path
	claim := func(partial string) { s.claim(d, partial) }
	if d.image.IsMissing {
		return saving.Make(path, data, claim) //nolint:wrapcheck // WriteRefusal reads it.
	}
	if !isInPlace(path) {
		written, old, err := saving.Replace(path, data, d.image.Identity, claim)
		if old != nil {
			last := d.image
			s.late.Go(func() { s.takeLate(d, old, last) })
		}
		if !errors.Is(err, saving.ErrInPlace) {
			return written, err //nolint:wrapcheck // The same.
		}
	}
	return s.writeInPlace(d, data)
}

// writeInPlace has both the old and the new text in the journal before it touches the file.
func (s *Store) writeInPlace(d *document, data rope.Rope) (saving.Identity, error) {
	old, _, fits := textencoding.Encode(d.image.Base, d.image.FileEncoding)
	if !fits {
		return saving.Identity{}, errors.New("the file's own text doesn't fit its encoding")
	}
	next := d.image.draft()
	if err := next.do(operation{Kind: startWriting}); err != nil {
		return saving.Identity{}, err
	}
	if refusal := s.keep(d, next); refusal != nil {
		return saving.Identity{}, refusal
	}
	written, err := saving.InPlace(d.image.Path, old, data, d.image.Identity)
	if err != nil && !errors.Is(err, saving.ErrTorn) {
		next := d.image.draft()
		if next.do(operation{Kind: stopWriting}) == nil {
			_ = s.keep(d, next)
		}
	}
	return written, err //nolint:wrapcheck // WriteRefusal reads it.
}

// finishWriting finishes a save in place that was cut off, before anything takes the half of it for
// another program's text. It needs the document's lock.
func (s *Store) finishWriting(ctx context.Context, d *document) *protocol.Error {
	if d.image.Writing == nil {
		return nil
	}
	path := d.image.Path
	if refusal := s.access.Reach(ctx, path); refusal != nil {
		return refusal
	}
	old, _, _ := textencoding.Encode(d.image.Base, d.image.FileEncoding)
	data, _, _ := textencoding.Encode(d.image.Writing.Text, d.image.Writing.Encoding)
	isDone, err := saving.Finish(path, old, data)
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		s.log.Warn("a save that was cut off couldn't be finished", "error", withoutPath(err))
		return s.access.WriteRefusal(path, err)
	}
	s.log.Info("looked at a save that was cut off", "isFinished", isDone)
	next := d.image.draft()
	if next.do(operation{Kind: stopWriting}) != nil {
		return protocol.Failed()
	}
	// The file is read again, and is what the text is compared with.
	next.Revision = ""
	return s.keep(d, next)
}

// inPlace gives a function that says whether a file has to be written in place. What it depends on is
// looked up once.
func (s *Store) inPlace(ctx context.Context) func(path string) bool {
	var folders []string
	var mounted map[string]bool
	return func(path string) bool {
		if mounted == nil {
			folders, mounted = s.foldersInPlace(), saving.MountedIn(ctx, s.sockets)
		}
		for _, folder := range folders {
			if watching.IsWithin(folder, path) {
				return true
			}
		}
		return mounted[path]
	}
}

// foldersInPlace are the ones a person has set to be saved in place. The file is read each time, so a
// change counts at once.
func (s *Store) foldersInPlace() []string {
	body, err := os.ReadFile(filepath.Join(s.folder, "settings.json"))
	if errors.Is(err, fs.ErrNotExist) {
		return nil
	}
	var settings struct {
		SaveInPlace []string `json:"saveInPlace"`
	}
	if err == nil {
		err = json.Unmarshal(body, &settings)
	}
	if err != nil {
		s.log.Warn("the settings can't be read", "error", withoutPath(err))
		return nil
	}
	var folders []string
	for _, folder := range settings.SaveInPlace {
		folders = append(folders, filepath.Clean(folder))
		if resolved, err := filepath.EvalSymlinks(folder); err == nil {
			folders = append(folders, resolved)
		}
	}
	return folders
}

// Resume deals with what a runner that was killed left behind: saves that were cut off, files they had
// started, and changes to many files that weren't all saved.
func (s *Store) Resume(ctx context.Context) {
	s.keeping.Lock()
	s.mu.Lock()
	var left []*document
	for _, document := range s.byID {
		if document.image.Writing != nil || document.image.Partial != "" {
			left = append(left, document)
		}
	}
	s.mu.Unlock()
	s.keeping.Unlock()
	for _, d := range left {
		d.mu.Lock()
		if d.image.Writing != nil {
			_ = s.refresh(ctx, d)
		}
		s.cleanUp(ctx, d)
		s.release(d)
	}
	s.resumeGroups(ctx)
	s.tellOfList()
}

// cleanUp deletes a file that a save had started. It needs the document's lock.
func (s *Store) cleanUp(ctx context.Context, d *document) {
	partial := d.image.Partial
	if partial == "" || !files.IsPartial(partial) {
		return
	}
	_, refusal := access.Read(ctx, s.access, partial, func() (bool, error) {
		info, err := os.Lstat(partial)
		return err == nil && info.Mode().IsRegular(), nil
	})
	if refusal != nil {
		return
	}
	if err := os.Remove(partial); err != nil && !errors.Is(err, fs.ErrNotExist) {
		return
	}
	next := d.image.draft()
	next.Partial = ""
	_ = s.keep(d, next)
}

// withoutPath leaves the path out of a system error, since it ends up in the log.
func withoutPath(err error) error {
	var path *fs.PathError
	var link *os.LinkError
	switch {
	case errors.As(err, &path):
		return path.Err
	case errors.As(err, &link):
		return link.Err
	default:
		return err
	}
}
