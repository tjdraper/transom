package editorconfig

import (
	"context"
	"crypto/sha256"
	"log/slog"
	"os"
	"path/filepath"
	"sync"
	"time"

	"github.com/tjdraper/transom/Runner/internal/watching"
)

// settles is how long a program gets to finish writing, so half a file isn't taken for a change.
const settles = 50 * time.Millisecond

// Follower hears of changes to the .editorconfig files between a project's root and the files asked
// about in it.
type Follower struct {
	ctx     context.Context
	reader  *Reader
	watcher *watching.Watcher
	log     *slog.Logger
	root    string
	tell    func()

	mu sync.Mutex
	// followed are by their own paths.
	followed map[string]*followed
}

type followed struct {
	stop func()
	// ready closes once it's watched, and what it held then is known.
	ready chan struct{}
	// at is the nearest folder that was there when it was last looked at, which is what's watched.
	at      folder
	last    content
	isKnown bool
}

type folder struct {
	path string
	info os.FileInfo
}

func nearest(path string) folder {
	for {
		info, err := os.Stat(path)
		if (err == nil && info.IsDir()) || path == filepath.Dir(path) {
			return folder{path: path, info: info}
		}
		path = filepath.Dir(path)
	}
}

// content is what a file held, or that there was none to read.
type content struct {
	isThere bool
	hash    [sha256.Size]byte
}

// Follow makes a follower for the project at root, which calls tell until ctx is cancelled.
func (r *Reader) Follow(
	ctx context.Context, watcher *watching.Watcher, root string, log *slog.Logger, tell func(),
) *Follower {
	follower := &Follower{
		ctx: ctx, reader: r, watcher: watcher, log: log, root: root, tell: tell, followed: map[string]*followed{},
	}
	context.AfterFunc(ctx, follower.stop)
	return follower
}

// Add follows the .editorconfig of each folder from the one holding path up to the root. They're
// watched by the time it returns, unless ctx is cancelled first.
func (f *Follower) Add(ctx context.Context, path string) {
	if !isUsable(path) {
		return
	}
	path = filepath.Clean(path)
	for folder := filepath.Dir(path); watching.IsWithin(f.root, folder); folder = filepath.Dir(folder) {
		if candidate := filepath.Join(folder, name); !f.reader.Access.AsksMore(candidate, path) {
			ready := f.follow(candidate)
			if ready == nil {
				return
			}
			select {
			case <-ready:
			case <-ctx.Done():
				return
			case <-f.ctx.Done():
				return
			}
		}
		if folder == filepath.Dir(folder) {
			return
		}
	}
}

// follow gives nil once the follower has stopped.
func (f *Follower) follow(path string) <-chan struct{} {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.ctx.Err() != nil {
		return nil
	}
	if already := f.followed[path]; already != nil {
		return already.ready
	}
	return f.watch(path, &followed{}).ready
}

// watch needs the lock.
func (f *Follower) watch(path string, file *followed) *followed {
	file.ready, file.at = make(chan struct{}), nearest(filepath.Dir(path))
	f.followed[path] = file
	isFirst := true
	// The watcher calls this from one goroutine, first once the file is watched.
	file.stop = f.watcher.File(path, func() {
		if isFirst {
			isFirst = false
			f.look(path, file)
			close(file.ready)
			return
		}
		select {
		case <-time.After(settles):
		case <-f.ctx.Done():
			return
		}
		f.look(path, file)
		f.watchBelowAgain(filepath.Dir(path))
	}, func(err error) {
		f.log.Warn("an .editorconfig can't be watched for changes", "limited", watching.IsLimit(err))
	})
	return file
}

// look tells of a change since the file was last looked at.
func (f *Follower) look(path string, file *followed) {
	at := nearest(filepath.Dir(path))
	text, refusal := f.reader.textOf(f.ctx, path, map[string]bool{})
	// There's no saying what it holds, as while macOS is asking about its folder.
	if refusal != nil || f.ctx.Err() != nil {
		return
	}
	now := content{}
	if text != nil {
		now = content{isThere: true, hash: sha256.Sum256([]byte(*text))}
	}
	f.mu.Lock()
	isCurrent := f.followed[path] == file
	isNews := isCurrent && file.isKnown && now != file.last
	if isCurrent {
		file.at, file.last, file.isKnown = at, now, true
	}
	f.mu.Unlock()
	if isNews {
		f.tell()
	}
}

// watchBelowAgain is for a folder that was moved or replaced. Nothing watching a folder below it
// hears of that, and would go on watching the one that moved.
func (f *Follower) watchBelowAgain(above string) {
	f.mu.Lock()
	defer f.mu.Unlock()
	for path, file := range f.followed {
		parent := filepath.Dir(path)
		if parent == above || !watching.IsWithin(above, parent) {
			continue
		}
		at := nearest(parent)
		if at.path == file.at.path && os.SameFile(at.info, file.at.info) {
			continue
		}
		file.stop()
		f.watch(path, &followed{last: file.last, isKnown: file.isKnown})
	}
}

func (f *Follower) stop() {
	f.mu.Lock()
	defer f.mu.Unlock()
	for _, file := range f.followed {
		file.stop()
	}
	f.followed = nil
}
