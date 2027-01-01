package documents

import (
	"context"
	"errors"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/files"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/rope"
	"github.com/tjdraper/transom/Runner/internal/saving"
	"github.com/tjdraper/transom/Runner/internal/textencoding"
)

const (
	// A file is read once nothing has written to it for quiet, or for quietIfEmpty when it has just been
	// emptied, since many programs empty a file before writing it. settlesWithin is for one that never
	// stops being written.
	quiet         = 50 * time.Millisecond
	quietIfEmpty  = 500 * time.Millisecond
	settlesWithin = 2 * time.Second
)

// reading is a file as it was found.
type reading struct {
	path      string
	isMissing bool
	// isSame is whether it's as it was the last time, so its text wasn't read.
	isSame     bool
	isWritable bool
	text       rope.Rope
	encoding   string
	identity   saving.Identity
	revision   string
	// hasSeveralNames is whether the file has hard links.
	hasSeveralNames bool
}

// read finds a document's file, wherever it is now. It mustn't use the document itself, since it can
// go on after its caller has given up.
func (s *Store) read(ctx context.Context, last details, limit sizeLimit) (reading, *protocol.Error) {
	return access.Read(ctx, s.access, last.Path, func() (reading, error) {
		if last.HasText && last.Revision != "" {
			settle(last.Path, last)
		}
		return readNow(last, limit)
	})
}

// settle waits for a file that has changed to stop changing.
func settle(path string, last details) {
	giveUp := time.Now().Add(settlesWithin)
	for time.Now().Before(giveUp) {
		info, err := os.Stat(path)
		wait := quiet
		if err == nil {
			if files.RevisionOf(info) == last.Revision {
				return
			}
			_, _, changed := files.Numbers(info)
			since := time.Since(time.Unix(0, max(changed, info.ModTime().UnixNano())))
			if info.Size() == 0 && last.Identity.Size > 0 {
				wait = quietIfEmpty
			}
			// A clock that's ahead, such as a network disk's, would never be quiet.
			if wait -= since; wait <= 0 || since < 0 {
				return
			}
		} else if last.IsMissing {
			return
		}
		// One that was emptied is usually written a moment later.
		time.Sleep(min(wait, quiet))
		if _, again := os.Stat(path); err != nil && again != nil {
			return
		}
	}
}

func readNow(last details, limit sizeLimit) (reading, error) {
	found := reading{path: last.Path}
	info, err := os.Lstat(last.Path)
	if err == nil && info.Mode()&fs.ModeSymlink != 0 {
		// It was a file, and leads to one now.
		if found.path, err = filepath.EvalSymlinks(last.Path); err == nil {
			info, err = os.Lstat(found.path)
		}
	}
	isGone := errors.Is(err, fs.ErrNotExist) || errors.Is(err, syscall.ENOTDIR)
	if err != nil && !isGone {
		return found, err //nolint:wrapcheck // Refusal reads it.
	}
	if last.Identity != (saving.Identity{}) && !last.HasSeveralNames && (isGone || saving.IdentityOf(info).Inode != last.Identity.Inode) {
		if moved, ok := movedTo(last.Path, last.Identity); ok && (isGone || !isBackup(moved, last.Path)) {
			found.path = moved
			if info, err = os.Lstat(moved); err != nil {
				return found, err //nolint:wrapcheck // The same.
			}
			isGone = false
		}
	}
	if isGone {
		found.isMissing, found.isWritable = true, true
		return found, nil
	}
	if !info.Mode().IsRegular() {
		return found, protocol.Unreadable("wrongKind", "That isn't a file.")
	}
	found.isWritable, found.hasSeveralNames = saving.IsWritable(found.path), saving.HasSeveralNames(info)
	found.identity, found.revision = saving.IdentityOf(info), files.RevisionOf(info)
	if last.HasText && !last.IsMissing && found.revision == last.Revision && found.path == last.Path {
		found.isSame = true
		return found, nil
	}
	data, info, err := readWhole(found.path, limit)
	if err != nil {
		return found, err
	}
	found.identity, found.revision = saving.IdentityOf(info), files.RevisionOf(info)
	var isText bool
	// The same bytes can be text in two encodings, so what's known of them comes first.
	if last.FileEncoding != "" && (last.IsChosen || found.revision == last.Revision) {
		found.encoding = last.FileEncoding
		found.text, isText = textencoding.DecodeAs(data, last.FileEncoding)
	}
	if !isText {
		found.text, found.encoding, isText = textencoding.Decode(data)
	}
	if !isText {
		return found, protocol.NotText()
	}
	return found, nil
}

// sizeLimit refuses a file that's too large to read.
type sizeLimit func(size int64) *protocol.Error

// readWhole reads all of a file, as it was at one moment.
func readWhole(path string, limit sizeLimit) (rope.Rope, fs.FileInfo, error) {
	const tries = 5
	for try := 1; ; try++ {
		file, err := os.OpenFile(path, os.O_RDONLY|syscall.O_NONBLOCK, 0) //nolint:gosec // G304: a client can read any file its user can.
		if err != nil {
			return rope.Rope{}, nil, err //nolint:wrapcheck // Refusal reads it.
		}
		data, before, after, err := readOpened(file, limit)
		_ = file.Close()
		if err != nil {
			return rope.Rope{}, nil, err
		}
		if files.RevisionOf(before) == files.RevisionOf(after) || try == tries {
			// The older one, so a change meanwhile still looks like one.
			return data, before, nil
		}
	}
}

func readOpened(file *os.File, limit sizeLimit) (data rope.Rope, before, after fs.FileInfo, err error) {
	if before, err = file.Stat(); err != nil {
		return rope.Rope{}, nil, nil, err //nolint:wrapcheck // The same.
	}
	if limit != nil {
		if refusal := limit(before.Size()); refusal != nil {
			return rope.Rope{}, nil, nil, refusal
		}
	}
	if data, err = readAll(file); err != nil {
		return rope.Rope{}, nil, nil, err
	}
	after, err = file.Stat()
	return data, before, after, err //nolint:wrapcheck // The same.
}

func readAll(from io.Reader) (rope.Rope, error) {
	const atOnce = 1 << 20
	var data rope.Builder
	buffer := make([]byte, atOnce)
	for {
		count, err := io.ReadFull(from, buffer)
		data.Add(string(buffer[:count]))
		if errors.Is(err, io.EOF) || errors.Is(err, io.ErrUnexpectedEOF) {
			return data.Rope(), nil
		}
		if err != nil {
			return rope.Rope{}, err //nolint:wrapcheck // The same.
		}
	}
}

// isBackup is for a program that renames the file and writes a new one with its name. The new one is
// the file then.
func isBackup(moved, path string) bool {
	name := filepath.Base(path)
	stem := strings.TrimSuffix(name, filepath.Ext(name))
	if stem == "" {
		stem = name
	}
	return strings.Contains(filepath.Base(moved), stem)
}

// refresh brings a document up to date with its file. It's refused when the file can't be read, and
// the document is then as it was. It needs the document's lock.
func (s *Store) refresh(ctx context.Context, d *document) *protocol.Error {
	return s.refreshWithin(ctx, d, s.limit(d, false, 0))
}

// limit refuses a file that's more than this computer can hold, or than a client's own limit, if it has
// one.
func (s *Store) limit(d *document, isLocal bool, largest int64) sizeLimit {
	most := s.mostFor(d, isLocal)
	return func(size int64) *protocol.Error {
		switch {
		case size > most:
			return protocol.TooLarge(size, most)
		case largest > 0 && size > largest:
			return protocol.OverLargest(size)
		default:
			return nil
		}
	}
}

func (s *Store) refreshWithin(ctx context.Context, d *document, limit sizeLimit) *protocol.Error {
	if refusal := s.finishWriting(ctx, d); refusal != nil {
		return refusal
	}
	found := reading{path: d.image.Path, isMissing: true, isWritable: true}
	if !d.image.IsScratch {
		var refusal *protocol.Error
		if found, refusal = s.read(ctx, d.image.details, limit); refusal != nil {
			return refusal
		}
	}
	d.isWritable = found.isWritable
	if found.path != d.image.Path && !s.relocate(d, found.path) {
		// The file it was renamed over has a document of its own, which has the text now.
		found = reading{path: d.image.Path, isMissing: true}
	}
	if found.isSame {
		return nil
	}
	before := d.image
	next := before.draft()
	next.Path = found.path
	var changes []protocol.Change
	switch {
	case found.isMissing:
		// A version that had a text can't come to mean that there's none, once the text is let go of.
		meansNoText := before.Version > 0 && before.Hash == "" && !before.HasUnknownHash
		if before.IsMissing && (before.HasText || meansNoText) {
			return nil
		}
		next.IsMissing = true
		if !before.HasText {
			next.Version = before.Highest + 1
			next.Highest, next.Hash, next.HasUnknownHash, next.isWhole = next.Version, "", false, true
			if next.FileEncoding == "" {
				next.Encoding, next.FileEncoding = textencoding.UTF8, textencoding.UTF8
			}
		}
	case !before.HasText:
		next.start(found, s.small)
		if len(d.followers) > 0 {
			changes = []protocol.Change{{Start: 0, End: 0, Text: found.text.String()}}
		}
	default:
		if next.Encoding == next.FileEncoding || !next.HasBase {
			next.Encoding = found.encoding
		}
		if !next.HasBase || !rope.Equal(found.text, next.Base) {
			var err error
			if changes, err = next.takeFile(found.text); err != nil {
				s.log.Error("a file's change couldn't be merged", "error", err)
				return protocol.Failed()
			}
			next.ChangedAt = time.Now().UTC()
		}
		next.FileEncoding, next.IsMissing = found.encoding, false
	}
	if !found.isMissing {
		next.Identity, next.Revision, next.HasSeveralNames = found.identity, found.revision, found.hasSeveralNames
	}
	if refusal := s.keep(d, next); refusal != nil {
		if found.path != before.Path {
			s.relocate(d, before.Path)
		}
		return refusal
	}
	if !d.image.isSmall(s.small) && !before.HasText {
		s.changedSize(false)
	}
	if isTold(&before, &d.image) {
		if changes == nil || before.Version == d.image.Version {
			changes = []protocol.Change{}
		}
		d.tell(nil, before.Version, changes, protocol.Source{Kind: "file"})
	}
	return nil
}

// start is for a document whose text nobody had.
func (d *draft) start(found reading, small int64) {
	// Reading all of a large one again is worth it only to find that a client's text is still right.
	hash := ""
	if d.Hash != "" || found.text.Size() <= small {
		hash = hashOf(found.text)
	}
	// The same file as it was, read the same way, has the same text.
	isSame := d.HasUnknownHash && d.Revision != "" && d.Revision == found.revision && d.FileEncoding == found.encoding
	if d.Version == 0 || (!isSame && (d.HasUnknownHash || d.Hash != hash)) {
		d.Version = d.Highest + 1
		d.Highest = d.Version
		d.ChangedAt = time.Now().UTC()
	}
	d.texts = texts{Text: found.text, Base: found.text}
	d.HasText, d.HasBase, d.IsMissing, d.Hash, d.HasUnknownHash, d.isWhole = true, true, false, hash, hash == "", true
	d.Encoding, d.FileEncoding = found.encoding, found.encoding
}

// isTold is whether there's anything in the difference that a client sees.
func isTold(before, after *image) bool {
	if before.Version != after.Version || before.Path != after.Path || before.IsMissing != after.IsMissing ||
		before.Encoding != after.Encoding || before.isUnsaved() != after.isUnsaved() || len(before.Conflicts) != len(after.Conflicts) {
		return true
	}
	for i := range after.Conflicts {
		if before.Conflicts[i].ID != after.Conflicts[i].ID {
			return true
		}
	}
	return false
}

// follow watches the document's file while anyone has it open. It needs the document's lock.
func (s *Store) follow(d *document) {
	if d.unwatch != nil {
		d.unwatch()
	}
	if d.image.IsScratch {
		// Saving it as a file is what gives it something to watch.
		d.unwatch = func() {}
		return
	}
	path := d.image.Path
	d.unwatch = s.watcher.File(path, func() {
		d.mu.Lock()
		last := d.image.details
		d.mu.Unlock()
		if last.HasText {
			// Edits don't wait while the file settles.
			settle(path, last)
		}
		d.mu.Lock()
		if len(d.followers) > 0 && d.image.Path == path {
			if refusal := s.refresh(context.Background(), d); refusal != nil {
				s.log.Info("a file that changed can't be read now", "code", int(refusal.Code))
			}
		}
		s.release(d)
		s.tellOfList()
	}, func(err error) {
		s.log.Warn("an open file isn't watched", "error", err)
	})
}

// relocate gives a document another path, and reports false when the file there has a document of its
// own. The caller commits the image. It needs the document's lock.
func (s *Store) relocate(d *document, path string) bool {
	s.mu.Lock()
	other := s.byPath[path]
	s.mu.Unlock()
	if other != nil && other != d {
		// One whose file was gone, with nothing to lose, only stands in the way.
		if !other.mu.TryLock() {
			return false
		}
		isFree := len(other.followers) == 0 && other.image.IsMissing && !other.image.hasSomethingToLose()
		if isFree {
			s.forget(other)
		}
		other.mu.Unlock()
		if !isFree {
			return false
		}
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.byPath[d.image.Path] == d {
		delete(s.byPath, d.image.Path)
	}
	s.byPath[path] = d
	if d.unwatch != nil {
		go s.followAgain(d, path)
	}
	return true
}

// followAgain watches a file at its new path. It's done apart, since the watch on the old one may be
// what's calling.
func (s *Store) followAgain(d *document, path string) {
	d.mu.Lock()
	defer s.release(d)
	if d.unwatch != nil && d.image.Path == path {
		s.follow(d)
	}
}
