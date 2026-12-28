// Package folders lists the folders on the runner's computer.
package folders

import (
	"context"
	"encoding/json"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"syscall"
	"time"
	"unicode/utf8"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// patience is how long a folder macOS guards can take to open before the runner says that macOS is
// waiting for an answer.
const patience = 5 * time.Second

// Lister lists folders. macOS holds up whoever opens a folder it guards until someone answers its
// question on the Mac's own screen, so a client is told about that instead of being left waiting.
type Lister struct {
	home     string
	isMac    bool
	patience time.Duration
	read     func(path string) ([]fs.DirEntry, error)

	mu sync.Mutex
	// held are the guarded folders macOS is asking about. Each channel closes once it's answered.
	held map[string]chan struct{}
}

// NewLister makes a lister for the user whose home folder is home.
func NewLister(home string) *Lister {
	return &Lister{
		home: home, isMac: runtime.GOOS == "darwin", patience: patience,
		read: os.ReadDir, held: map[string]chan struct{}{},
	}
}

type listing struct {
	entries []protocol.Entry
	err     error
}

// List is what's in the folder at path, by name.
func (l *Lister) List(ctx context.Context, path string) ([]protocol.Entry, *protocol.Error) {
	var guarded guard
	var tooLong <-chan time.Time
	if l.isMac {
		var found bool
		if guarded, found = guardOf(l.home, path); found {
			timer := time.NewTimer(l.patience)
			defer timer.Stop()
			tooLong = timer.C
		}
	}

	// Each attempt while macOS is asking would hold up another thread, so there's only one.
	if answered := l.heldUp(guarded.folder); answered != nil {
		select {
		case <-answered:
		case <-tooLong:
			return nil, needsAccess(guarded, "macOS is asking about this folder on the Mac's own screen.")
		case <-ctx.Done():
			return nil, protocol.Cancelled()
		}
	}

	done := make(chan listing, 1)
	finished := make(chan struct{})
	go func() {
		defer close(finished)
		found, err := l.read(path)
		if err != nil {
			done <- listing{err: err}
			return
		}
		done <- listing{entries: entriesOf(path, found)}
	}()
	select {
	case listed := <-done:
		if listed.err != nil {
			return nil, l.refusal(path, guarded, listed.err)
		}
		return listed.entries, nil
	case <-tooLong:
		l.hold(guarded.folder, finished)
		return nil, needsAccess(guarded, "macOS is asking about this folder on the Mac's own screen.")
	case <-ctx.Done():
		if guarded.folder != "" {
			l.hold(guarded.folder, finished)
		}
		return nil, protocol.Cancelled()
	}
}

func (l *Lister) heldUp(folder string) chan struct{} {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.held[folder]
}

func (l *Lister) hold(folder string, finished chan struct{}) {
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.held[folder] != nil {
		return
	}
	l.held[folder] = finished
	go func() {
		<-finished
		l.mu.Lock()
		defer l.mu.Unlock()
		delete(l.held, folder)
	}()
}

func (l *Lister) refusal(path string, guarded guard, err error) *protocol.Error {
	switch {
	case errors.Is(err, fs.ErrNotExist):
		return protocol.NotFound("path", "There's nothing at that path.")
	case errors.Is(err, syscall.ENOTDIR):
		return protocol.Unreadable("wrongKind", "That isn't a folder.")
	// macOS refuses with EPERM what the folder's own permissions, which give EACCES, allow.
	case l.isMac && errors.Is(err, syscall.EPERM):
		if guarded.folder == "" {
			guarded = guard{folder: path, setting: fullDiskAccess}
		}
		return needsAccess(guarded, "macOS is keeping the runner out of this folder.")
	case errors.Is(err, fs.ErrPermission):
		return protocol.Unreadable("denied", "The runner isn't allowed to read this folder.")
	default:
		return protocol.Failed()
	}
}

func needsAccess(guarded guard, message string) *protocol.Error {
	return protocol.NeedsAccess(guarded.folder, guarded.setting, message)
}

func entriesOf(folder string, found []fs.DirEntry) []protocol.Entry {
	entries := make([]protocol.Entry, 0, len(found))
	for _, item := range found {
		entry := protocol.Entry{Name: item.Name(), Kind: kindOf(item.Type())}
		if item.Type()&fs.ModeSymlink != 0 {
			entry.Link = true
			entry.Kind = kindOfLink(folder, item.Name())
		}
		if !utf8.ValidString(entry.Name) {
			entry.Name = strings.ToValidUTF8(entry.Name, "\uFFFD")
			entry.Unusable = true
		}
		entries = append(entries, entry)
	}
	return entries
}

func kindOf(mode fs.FileMode) string {
	switch {
	case mode.IsRegular():
		return "file"
	case mode.IsDir():
		return "folder"
	default:
		return "other"
	}
}

func kindOfLink(folder, name string) string {
	target, err := filepath.EvalSymlinks(filepath.Join(folder, name))
	if err != nil {
		return "other"
	}
	info, err := os.Stat(target)
	if err != nil {
		return "other"
	}
	// A tree that followed a link back to a folder it's in would never end.
	if inside, err := filepath.EvalSymlinks(folder); err != nil || (info.IsDir() && holds(target, inside)) {
		return "other"
	}
	return kindOf(info.Mode())
}

func holds(folder, path string) bool {
	relative, err := filepath.Rel(folder, path)
	return err == nil && relative != ".." && !strings.HasPrefix(relative, "../")
}

// answerRoom is what an answer needs besides its folders.
const answerRoom = 64 << 10

// ListAll answers folders/list. A folder that would make the answer too large for one message is
// refused, and the others are still answered.
func (l *Lister) ListAll(ctx context.Context, asked protocol.ListFolders) (protocol.ListFoldersResult, *protocol.Error) {
	result := protocol.ListFoldersResult{Folders: []protocol.Folder{}}
	for _, folder := range asked.Folders {
		if !filepath.IsAbs(folder.Path) {
			return result, protocol.InvalidParams()
		}
	}
	room := protocol.MaxMessageSize - answerRoom
	for _, folder := range asked.Folders {
		listed := protocol.Folder{Path: folder.Path}
		listed.Entries, listed.Error = l.List(ctx, folder.Path)
		if ctx.Err() != nil {
			return result, protocol.Cancelled()
		}
		if asked.Follow && listed.Error == nil {
			listed.NotWatched = &protocol.NotWatched{Reason: "unavailable"}
		}
		body, err := json.Marshal(listed)
		if err != nil {
			return result, protocol.Failed()
		}
		if len(body) > room {
			listed = protocol.Folder{Path: folder.Path, Error: protocol.Unreadable("tooLarge", "The folder holds too much to list.")}
		} else {
			room -= len(body)
		}
		result.Folders = append(result.Folders, listed)
	}
	return result, nil
}
