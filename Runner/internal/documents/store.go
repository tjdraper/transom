// Package documents holds the runner's copy of each open file, and of each with unsaved edits, as §9 to
// §11 of the spec say.
//
// A document's lock is taken before the store's own, and several documents' in the order they were made.
package documents

import (
	"cmp"
	"context"
	"crypto/rand"
	"errors"
	"io/fs"
	"log/slog"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"time"
	"unicode/utf8"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/journal"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/saving"
	"github.com/tjdraper/transom/Runner/internal/spelling"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

// Options are what a store needs.
type Options struct {
	DataFolder string
	Access     *access.Access
	Watcher    *watching.Watcher
	Log        *slog.Logger
	// Name is this computer's, for text that came from no device.
	Name string
	// ContainerSockets are where to ask which files containers have mounted.
	ContainerSockets []string
	// Memory is how much this computer has, or 0 when that isn't known.
	Memory int64
	// SmallAtMost is how large a document can be for reading or writing all of it to cost nothing anyone
	// would notice, so its texts are kept whole. 0 is the usual.
	SmallAtMost int64
}

// Store is every document.
type Store struct {
	access  *access.Access
	watcher *watching.Watcher
	log     *slog.Logger
	folder  string
	// scratches is where the paths of scratch files are. Nothing is ever there.
	scratches string
	name      string
	sockets   []string
	memory    int64
	small     int64

	// keeping is for the journal, the groups, and putting a new image in a document.
	keeping sync.Mutex
	journal *journal.Journal
	groups  []group

	// isListStale is whether the list of files with unsaved edits has changed since it was told.
	isListStale atomic.Bool
	listChanged func()

	// late is for programs that may still be writing to files that a save has replaced.
	late sync.WaitGroup

	mu     sync.Mutex
	byID   map[string]*document
	byPath map[string]*document
}

// document is one file's, for as long as the runner knows of it.
type document struct {
	mu sync.Mutex
	// order is when it was made, which is the order several are locked in.
	order int64
	// image is read with this document's lock or the store's keeping lock, and written with both.
	image image
	// isKept is whether the journal has the texts.
	isKept     bool
	isWritable bool
	// isForgotten is set once another document has this one's place.
	isForgotten bool
	followers   map[*following]struct{}
	unwatch     func()
}

var made atomic.Int64

func newDocument(image image) *document {
	return &document{order: made.Add(1), image: image, isWritable: true, followers: map[*following]struct{}{}}
}

// Load reads what was kept.
func Load(options Options) (*Store, error) {
	s := &Store{
		access: options.Access, watcher: options.Watcher, log: options.Log, folder: options.DataFolder,
		sockets: options.ContainerSockets, name: options.Name, memory: options.Memory, small: cmp.Or(options.SmallAtMost, smallAtMost), listChanged: func() {},
		byID: map[string]*document{}, byPath: map[string]*document{},
	}
	s.scratches = whereMissing(filepath.Join(options.DataFolder, "Scratch"))
	started := time.Now()
	histories := map[string]history{}
	opened, isDamaged, err := journal.Open(filepath.Join(options.DataFolder, "documents.journal"), func(body []byte) error {
		return s.take(histories, body)
	})
	if err != nil {
		return nil, err //nolint:wrapcheck // It says what failed.
	}
	s.journal = opened
	if isDamaged {
		s.log.Error("the journal of documents was damaged, so it was copied aside, and what could be read is used")
	}
	lost := s.restore(histories)
	if lost > 0 {
		s.log.Error("some unsaved edits couldn't be read, so a copy of the journal is kept", "documents", lost)
		if err := s.journal.SetAside(); err != nil {
			return nil, err //nolint:wrapcheck // It says what failed.
		}
	}
	kept := 0
	for _, document := range s.byID {
		s.byPath[document.image.Path] = document
		if document.isKept {
			kept++
		}
	}
	s.keeping.Lock()
	defer s.keeping.Unlock()
	if err := s.writeAfresh(); err != nil {
		// What's there is still whole.
		s.log.Error("the journal couldn't be written afresh", "error", err)
	} else if !isDamaged && lost == 0 {
		s.removeOtherCopies()
	}
	s.log.Info("read the documents", "known", len(s.byID), "unsaved", kept, "took", time.Since(started).Round(time.Millisecond))
	return s, nil
}

// restore makes the documents that the journal has, and gives how many it can't. Those are forgotten, so
// that clients that have them open give back what they have.
func (s *Store) restore(histories map[string]history) (lost int) {
	for id, history := range histories {
		image, err := s.restored(history)
		if err != nil {
			s.log.Error("a document couldn't be read", "error", err)
			lost++
			continue
		}
		made := newDocument(image)
		made.isKept = image.hasSomethingToLose()
		s.byID[id] = made
	}
	return lost
}

// Close closes the journal, once nobody uses the store any more.
func (s *Store) Close() error {
	s.late.Wait()
	s.keeping.Lock()
	defer s.keeping.Unlock()
	return s.journal.Close() //nolint:wrapcheck // It says what failed.
}

// WhenListChanges sets what to call when a file joins the ones with unsaved edits, leaves them, or gets
// or loses a conflict. It's called with nothing locked.
func (s *Store) WhenListChanges(changed func()) {
	s.listChanged = changed
}

// tellOfList goes after a request's answer.
func (s *Store) tellOfList() {
	if s.isListStale.Swap(false) {
		s.listChanged()
	}
}

func isListed(i *image) bool {
	return i.isUnsaved() || len(i.Conflicts) > 0
}

// Unsaved lists the files with unsaved edits whose paths are wanted, and no scratch files.
func (s *Store) Unsaved(isWanted func(path string) bool) []protocol.UnsavedDocument {
	return s.listed(func(i *image) bool { return !i.IsScratch && isWanted(i.Path) })
}

// UnsavedAndScratch is the same, with every scratch file.
func (s *Store) UnsavedAndScratch(isWanted func(path string) bool) []protocol.UnsavedDocument {
	return s.listed(func(i *image) bool { return i.IsScratch || isWanted(i.Path) })
}

func (s *Store) listed(isWanted func(*image) bool) []protocol.UnsavedDocument {
	s.keeping.Lock()
	defer s.keeping.Unlock()
	s.mu.Lock()
	defer s.mu.Unlock()
	listed := []protocol.UnsavedDocument{}
	for _, document := range s.byID {
		image := &document.image
		if !isListed(image) || !isWanted(image) {
			continue
		}
		listed = append(listed, protocol.UnsavedDocument{
			Path: image.Path, DocumentID: image.ID, Version: image.Version, Conflicts: len(image.Conflicts), ChangedAt: image.ChangedAt,
			Scratch: image.IsScratch,
		})
	}
	slices.SortFunc(listed, func(a, b protocol.UnsavedDocument) int { return cmp.Compare(a.Path, b.Path) })
	return listed
}

// IsTaken reports whether a missing file at path still has unsaved edits, so nothing else can go there.
func (s *Store) IsTaken(ctx context.Context, path string) bool {
	at, _, refusal := s.locate(ctx, path)
	if refusal != nil {
		return false
	}
	s.keeping.Lock()
	defer s.keeping.Unlock()
	s.mu.Lock()
	defer s.mu.Unlock()
	document := s.byPath[at]
	if document == nil || !document.image.hasSomethingToLose() {
		return false
	}
	_, err := os.Lstat(at)
	return errors.Is(err, fs.ErrNotExist)
}

// location is where a file really is, or would be.
type location struct {
	path      string
	isMissing bool
}

// locate gives the real path of a file, and whether anything is there. For a missing one, it's the
// real path of its folder with its name.
func (s *Store) locate(ctx context.Context, path string) (spelled string, isThere bool, refusal *protocol.Error) {
	if !filepath.IsAbs(path) || strings.ContainsRune(path, 0) || !utf8.ValidString(path) {
		return "", false, protocol.InvalidParams()
	}
	path = filepath.Clean(path)
	at, refusal := access.Read(ctx, s.access, path, func() (location, error) {
		resolved, err := filepath.EvalSymlinks(path)
		if errors.Is(err, fs.ErrNotExist) {
			return location{path: whereMissing(path), isMissing: true}, nil
		}
		if err != nil {
			return location{}, err //nolint:wrapcheck // Refusal reads it.
		}
		info, err := os.Stat(resolved)
		if err != nil {
			return location{}, err //nolint:wrapcheck // The same.
		}
		if !info.Mode().IsRegular() {
			return location{}, protocol.Unreadable("wrongKind", "That isn't a file.")
		}
		return location{path: spelledFile(resolved)}, nil
	})
	if refusal != nil {
		return "", false, refusal
	}
	if !utf8.ValidString(at.path) {
		return "", false, protocol.Unreadable("wrongKind", "The file's name isn't text.")
	}
	return at.path, !at.isMissing, nil
}

func whereMissing(path string) string {
	folder, name := filepath.Dir(path), filepath.Base(path)
	if spelled, err := spelling.Of(folder); err == nil {
		return filepath.Join(spelled, name)
	}
	if folder == path {
		return path
	}
	return filepath.Join(whereMissing(folder), name)
}

// spelledFile is careful with a file that has several names, since the system can answer with any.
func spelledFile(resolved string) string {
	spelled, err := spelling.Of(resolved)
	if err != nil {
		return resolved
	}
	if strings.EqualFold(spelled, resolved) {
		return spelled
	}
	folder, err := spelling.Of(filepath.Dir(resolved))
	if err != nil {
		return resolved
	}
	if info, err := os.Lstat(resolved); err == nil && filepath.Dir(spelled) == folder && !saving.HasSeveralNames(info) {
		return spelled
	}
	return filepath.Join(folder, filepath.Base(resolved))
}

// open locks the document at a path, making one if there's none. Nothing has been read for a new one,
// whose version is 0.
func (s *Store) open(ctx context.Context, path string) (opened *document, isThere bool, refusal *protocol.Error) {
	for {
		at, isThere, refusal := s.locate(ctx, path)
		if refusal != nil {
			return nil, false, refusal
		}
		known := s.at(at, isThere)
		known.mu.Lock()
		if !known.isForgotten && known.image.Path == at {
			return known, isThere, nil
		}
		known.mu.Unlock()
	}
}

func (s *Store) at(path string, isThere bool) *document {
	var identity saving.Identity
	if isThere {
		if info, err := os.Stat(path); err == nil {
			identity = saving.IdentityOf(info)
		}
	}
	s.keeping.Lock()
	defer s.keeping.Unlock()
	s.mu.Lock()
	defer s.mu.Unlock()
	if known := s.byPath[path]; known != nil {
		return known
	}
	if isThere {
		if moved := s.movedFrom(identity); moved != nil {
			// Its own path leads back here once it's read.
			if _, err := os.Lstat(moved.image.Path); errors.Is(err, fs.ErrNotExist) && moved.mu.TryLock() {
				defer moved.mu.Unlock()
				delete(s.byPath, moved.image.Path)
				moved.image.Path = path
				s.byPath[path] = moved
				return moved
			}
		}
	}
	// A client can give back one that the runner has lost.
	added := newDocument(image{details: details{ID: newID(), Path: path, IsScratch: s.isForScratch(path)}})
	s.byID[added.image.ID], s.byPath[path] = added, added
	return added
}

// movedFrom finds a document whose file was renamed while nobody was looking. It needs both locks.
func (s *Store) movedFrom(identity saving.Identity) *document {
	if identity == (saving.Identity{}) {
		return nil
	}
	for _, document := range s.byID {
		if document.image.Identity == identity && document.unwatch == nil {
			return document
		}
	}
	return nil
}

func newID() string {
	return "doc_" + rand.Text()[:16]
}

// known locks the document with an ID.
func (s *Store) known(id string) (*document, *protocol.Error) {
	s.mu.Lock()
	found := s.byID[id]
	s.mu.Unlock()
	if found == nil {
		return nil, noDocument()
	}
	found.mu.Lock()
	if found.isForgotten {
		found.mu.Unlock()
		return nil, noDocument()
	}
	return found, nil
}

func noDocument() *protocol.Error {
	return protocol.NotFound("document", "There's no such document.")
}

// release unlocks a document, and lets go of its texts when nobody needs them.
func (s *Store) release(d *document) {
	defer d.mu.Unlock()
	if len(d.followers) > 0 {
		return
	}
	if d.image.Version == 0 {
		s.forget(d)
		return
	}
	if d.image.HasText && !d.image.hasSomethingToLose() {
		isLarge := !d.image.isSmall(s.small)
		if from := d.image.source; from != nil && from.copied != nil {
			s.removeCopies([]string{from.copied.name})
		}
		s.keeping.Lock()
		d.image = d.image.atRest(s.small)
		s.keeping.Unlock()
		if isLarge {
			s.changedSize(true)
		}
	}
}

// forget needs the document's lock.
func (s *Store) forget(d *document) {
	d.isForgotten = true
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.byID[d.image.ID] == d {
		delete(s.byID, d.image.ID)
	}
	if s.byPath[d.image.Path] == d {
		delete(s.byPath, d.image.Path)
	}
}

// keep commits one document's next image.
func (s *Store) keep(d *document, next *draft, forgotten ...string) *protocol.Error {
	if err := s.commit([]step{{document: d, draft: next}}, forgotten); err != nil {
		return s.access.WriteRefusal(s.folder, err)
	}
	return nil
}

// lockAll locks documents in the one order everyone uses, each once.
func lockAll(documents []*document) (locked []*document) {
	locked = slices.SortedFunc(slices.Values(documents), func(a, b *document) int { return cmp.Compare(a.order, b.order) })
	locked = slices.Compact(locked)
	for _, document := range locked {
		document.mu.Lock()
	}
	return locked
}

func (s *Store) releaseAll(locked []*document) {
	for _, document := range locked {
		s.release(document)
	}
}
