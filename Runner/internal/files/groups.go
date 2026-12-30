package files

import (
	"context"
	"crypto/sha256"
	"crypto/subtle"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"sync"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// groupsAtMost is how many can still be undone.
const groupsAtMost = 20

// groups remember what was copied in, so it can be taken back.
type groups struct {
	mu sync.Mutex
	// order has the oldest first.
	order []string
	byID  map[string]*group
}

type group struct {
	order  []string
	byPath map[string]*added
}

// added is one thing that was copied by itself, with whatever has been copied into it since.
type added struct {
	path string
	// seen tells whether anything in it has changed. It doesn't grow with a folder.
	seen fingerprint
	// trashed is where what it replaced is, or empty.
	trashed string
}

func (g *groups) add(id, path, trashed string) {
	if id == "" {
		return
	}
	g.mu.Lock()
	defer g.mu.Unlock()
	found := g.byID[id]
	if found == nil {
		found = &group{byPath: map[string]*added{}}
		g.keep(id, found)
	}
	for above := filepath.Dir(path); above != filepath.Dir(above); above = filepath.Dir(above) {
		if folder := found.byPath[above]; folder != nil {
			// One that can't be read any more has changed, which leaving it out says too.
			seen, _ := printOf(above, path)
			folder.seen = folder.seen.with(seen)
			return
		}
	}
	seen, _ := printOf(path, path)
	if found.byPath[path] == nil {
		found.order = append(found.order, path)
	}
	found.byPath[path] = &added{path: path, seen: seen, trashed: trashed}
}

// keep needs the lock.
func (g *groups) keep(id string, kept *group) {
	if g.byID == nil {
		g.byID = map[string]*group{}
	}
	g.byID[id] = kept
	g.order = append(g.order, id)
	if len(g.order) > groupsAtMost {
		delete(g.byID, g.order[0])
		g.order = g.order[1:]
	}
}

// take gives a group, which nobody else has until it's kept again.
func (g *groups) take(id string) *group {
	g.mu.Lock()
	defer g.mu.Unlock()
	found := g.byID[id]
	if found != nil {
		delete(g.byID, id)
		g.order = slices.DeleteFunc(g.order, func(other string) bool { return other == id })
	}
	return found
}

func (g *groups) giveBack(id string, left *group) {
	g.mu.Lock()
	defer g.mu.Unlock()
	if len(left.order) > 0 && g.byID[id] == nil {
		g.keep(id, left)
	}
}

// UndoAdding takes back what was copied with a group ID, the last first, and leaves what has changed
// since.
func (f *Files) UndoAdding(ctx context.Context, asked protocol.UndoAdding) (protocol.DeleteFilesResult, *protocol.Error) {
	result := protocol.DeleteFilesResult{Files: []protocol.FileOutcome{}}
	if !asked.Permanently && f.trash == nil {
		return result, protocol.NoTrash()
	}
	found := f.groups.take(asked.GroupID)
	if found == nil {
		return result, protocol.NotFound("group", "That can't be undone any more.")
	}
	left := &group{byPath: map[string]*added{}}
	for _, path := range slices.Backward(found.order) {
		item := found.byPath[path]
		outcome := protocol.FileOutcome{Path: path}
		outcome.Error = f.access.Reach(ctx, path)
		if outcome.Error == nil {
			outcome.Error = f.withoutEdits(path, func() *protocol.Error { return f.refusal(path, f.undo(item, asked.Permanently)) })
		}
		if outcome.Error != nil {
			left.order = append(left.order, path)
			left.byPath[path] = item
		}
		result.Files = append(result.Files, outcome)
	}
	slices.Reverse(left.order)
	f.groups.giveBack(asked.GroupID, left)
	f.log.Info("took back what was copied in", "things", len(found.order), "left", len(left.order))
	return result, nil
}

func (f *Files) undo(item *added, permanently bool) error {
	if item.trashed != "" {
		if _, err := os.Lstat(item.trashed); err != nil {
			return err //nolint:wrapcheck // WriteRefusal reads it.
		}
	}
	seen, err := printOf(item.path, item.path)
	switch {
	case errors.Is(err, fs.ErrNotExist):
		// Someone has deleted it already, which leaves room for what it replaced.
	case err != nil:
		return err
	case seen != item.seen:
		return protocol.OutOfDate()
	case permanently:
		err = os.RemoveAll(item.path)
	default:
		_, err = f.trash.take(item.path)
	}
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return err
	}
	if item.trashed == "" {
		return nil
	}
	return f.trash.putBack(item.trashed, item.path)
}

// fingerprint is the same for the same files, in whatever order they were added.
type fingerprint [sha256.Size]byte

func (p fingerprint) with(other fingerprint) fingerprint {
	subtle.XORBytes(p[:], p[:], other[:])
	return p
}

// printOf looks at path and everything in it, by their paths in base.
func printOf(base, path string) (fingerprint, error) {
	var sum fingerprint
	err := filepath.WalkDir(path, func(at string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.Name() == ".DS_Store" && at != path {
			// Finder leaves one in any folder it shows.
			return nil
		}
		info, err := entry.Info()
		if err != nil {
			return err //nolint:wrapcheck // WriteRefusal reads it.
		}
		one, err := printOfOne(base, at, info)
		sum = sum.with(one)
		return err
	})
	return sum, err //nolint:wrapcheck // The same.
}

func printOfOne(base, path string, info fs.FileInfo) (fingerprint, error) {
	relative, err := filepath.Rel(base, path)
	if err != nil {
		return fingerprint{}, err //nolint:wrapcheck // The same.
	}
	what := "folder"
	switch {
	case info.Mode()&fs.ModeSymlink != 0:
		if what, err = os.Readlink(path); err != nil {
			return fingerprint{}, err //nolint:wrapcheck // The same.
		}
	case !info.IsDir():
		_, file, _ := Numbers(info)
		what = fmt.Sprint(file, info.ModTime().UnixNano(), info.Size())
	}
	return sha256.Sum256(fmt.Appendf(nil, "%q %v %q", relative, info.Mode().Type(), what)), nil
}
