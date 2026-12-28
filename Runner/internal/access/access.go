// Package access reaches files and folders that macOS may be guarding.
package access

import (
	"context"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"sync"
	"syscall"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// patience is how long a folder macOS guards can take to open before the runner says that macOS is
// waiting for an answer.
const patience = 5 * time.Second

const beingAsked = "macOS is asking about this folder on the Mac's own screen."

// Access reads what macOS may guard. macOS holds up whoever opens a folder it guards until someone
// answers its question on the Mac's own screen, so a client is told about that instead of being left
// waiting.
type Access struct {
	Home     string
	IsMac    bool
	Patience time.Duration

	mu sync.Mutex
	// held are the guarded folders macOS is asking about. Each channel closes once it's answered.
	held map[string]chan struct{}
}

// New makes one for the user whose home folder is home.
func New(home string) *Access {
	return &Access{Home: home, IsMac: runtime.GOOS == "darwin", Patience: patience, held: map[string]chan struct{}{}}
}

type outcome[T any] struct {
	value T
	err   error
}

// Read runs read, which reads what's at path. It may go on after Read has given up on it, so it
// mustn't change anything.
func Read[T any](ctx context.Context, a *Access, path string, read func() (T, error)) (T, *protocol.Error) {
	var none T
	var guarded guard
	var tooLong <-chan time.Time
	if a.IsMac {
		var found bool
		if guarded, found = guardOf(a.Home, path); found {
			timer := time.NewTimer(a.Patience)
			defer timer.Stop()
			tooLong = timer.C
		}
	}

	// Each attempt while macOS is asking would hold up another thread, so there's only one.
	if answered := a.heldUp(guarded.folder); answered != nil {
		select {
		case <-answered:
		case <-tooLong:
			return none, needsAccess(guarded, beingAsked)
		case <-ctx.Done():
			return none, protocol.Cancelled()
		}
	}

	done := make(chan outcome[T], 1)
	finished := make(chan struct{})
	go func() {
		defer close(finished)
		value, err := read()
		done <- outcome[T]{value: value, err: err}
	}()
	select {
	case result := <-done:
		if result.err != nil {
			return none, a.Refusal(path, result.err)
		}
		return result.value, nil
	case <-tooLong:
		a.hold(guarded.folder, finished)
		return none, needsAccess(guarded, beingAsked)
	case <-ctx.Done():
		if guarded.folder != "" {
			a.hold(guarded.folder, finished)
		}
		return none, protocol.Cancelled()
	}
}

// Reach makes sure macOS lets the runner in where path is, or would be. A change to a file goes
// after this, since one that was held up would still happen once macOS was answered, long after its
// client had been told that it didn't.
func (a *Access) Reach(ctx context.Context, path string) *protocol.Error {
	if !a.IsMac {
		return nil
	}
	if _, found := guardOf(a.Home, path); !found {
		return nil
	}
	_, refusal := Read(ctx, a, path, func() (struct{}, error) {
		folder := path
		for {
			if info, err := os.Stat(folder); err == nil && info.IsDir() {
				break
			}
			above := filepath.Dir(folder)
			if above == folder {
				return struct{}{}, nil
			}
			folder = above
		}
		opened, err := os.Open(folder) //nolint:gosec // G304: a client can name any folder its user can open.
		if err != nil {
			// Only macOS's own refusal matters here. Whatever comes next finds the rest.
			if errors.Is(err, syscall.EPERM) {
				return struct{}{}, err //nolint:wrapcheck // Refusal reads it.
			}
			return struct{}{}, nil
		}
		return struct{}{}, opened.Close() //nolint:wrapcheck // The same.
	})
	return refusal
}

func (a *Access) heldUp(folder string) chan struct{} {
	a.mu.Lock()
	defer a.mu.Unlock()
	return a.held[folder]
}

func (a *Access) hold(folder string, finished chan struct{}) {
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.held[folder] != nil {
		return
	}
	a.held[folder] = finished
	go func() {
		<-finished
		a.mu.Lock()
		defer a.mu.Unlock()
		delete(a.held, folder)
	}()
}

// Refusal is what a client is told when reading path failed with err.
func (a *Access) Refusal(path string, err error) *protocol.Error {
	var refusal *protocol.Error
	switch {
	case errors.As(err, &refusal):
		return refusal
	case errors.Is(err, fs.ErrNotExist):
		return protocol.NotFound("path", "There's nothing at that path.")
	case errors.Is(err, syscall.ENOTDIR):
		return protocol.Unreadable("wrongKind", "That isn't a folder.")
	case a.isGuarding(err):
		return a.guarding(path)
	case errors.Is(err, fs.ErrPermission):
		return protocol.Unreadable("denied", "The runner isn't allowed to read this.")
	default:
		return protocol.Failed()
	}
}

// WriteRefusal is what a client is told when changing what's at path failed with err.
func (a *Access) WriteRefusal(path string, err error) *protocol.Error {
	var refusal *protocol.Error
	switch {
	case errors.As(err, &refusal):
		return refusal
	case errors.Is(err, fs.ErrNotExist):
		return protocol.NotFound("path", "There's nothing at that path.")
	case errors.Is(err, fs.ErrExist):
		return protocol.AlreadyExists()
	case a.isGuarding(err):
		if _, found := guardOf(a.Home, path); found {
			return a.guarding(path)
		}
		// Outside those folders, EPERM is as likely to be a locked file.
		return protocol.WriteFailed("denied")
	case errors.Is(err, fs.ErrPermission):
		return protocol.WriteFailed("denied")
	case errors.Is(err, syscall.EROFS):
		return protocol.WriteFailed("readOnly")
	case errors.Is(err, syscall.ENOSPC), errors.Is(err, syscall.EDQUOT):
		return protocol.WriteFailed("full")
	default:
		return protocol.WriteFailed("other")
	}
}

// isGuarding is whether it's macOS that refused. It gives EPERM for what the folder's own
// permissions, which give EACCES, allow.
func (a *Access) isGuarding(err error) bool {
	return a.IsMac && errors.Is(err, syscall.EPERM)
}

func (a *Access) guarding(path string) *protocol.Error {
	guarded, found := guardOf(a.Home, path)
	if !found {
		guarded = guard{folder: path, setting: fullDiskAccess}
	}
	return needsAccess(guarded, "macOS is keeping the runner out of this folder.")
}

func needsAccess(guarded guard, message string) *protocol.Error {
	return protocol.NeedsAccess(guarded.folder, guarded.setting, message)
}
