package watching

import (
	"errors"
	"fmt"
	"path/filepath"
	"sync"

	"golang.org/x/sys/unix"
)

// Watcher watches folders, for as many as ask. One folder is watched with kqueue, since FSEvents
// always takes in everything below it, which in an ignored folder can be hundreds of thousands of
// files.
type Watcher struct {
	mu    sync.Mutex
	queue *queue
	// trees counts the projects being watched, each with a stream of its own.
	trees int
}

// IsWatching reports whether anything is watched.
func (w *Watcher) IsWatching() bool {
	w.mu.Lock()
	defer w.mu.Unlock()
	return w.queue != nil || w.trees > 0
}

func (w *Watcher) countTrees(change int) {
	w.mu.Lock()
	defer w.mu.Unlock()
	w.trees += change
}

// New makes a watcher with nothing to watch.
func New() *Watcher {
	return &Watcher{}
}

// queue is one kqueue, open while there's anything to watch.
type queue struct {
	fd      int
	folders map[int]func(FolderEvent)
}

const queueStops = 1

// Folder watches what's directly in the folder at path, until stop is called. It calls tell from one
// goroutine, which mustn't wait or call stop.
func (w *Watcher) Folder(path string, tell func(FolderEvent)) (stop func(), err error) {
	return w.watch(path, unix.O_DIRECTORY, unix.NOTE_WRITE, tell)
}

// fileIn watches one file, and its folder too, since that's what hears of another taking its place.
func (w *Watcher) fileIn(folder, name string, tell func()) (stop func(), err error) {
	stopFolder, err := w.Folder(folder, func(FolderEvent) { tell() })
	if err != nil {
		return nil, err
	}
	stopFile, err := w.watch(filepath.Join(folder, name), 0, unix.NOTE_WRITE|unix.NOTE_EXTEND|unix.NOTE_ATTRIB, func(FolderEvent) { tell() })
	if IsLimit(err) {
		stopFolder()
		return nil, err
	}
	if err != nil {
		// It isn't there, or can't be read.
		return stopFolder, nil //nolint:nilerr // The folder says when that changes.
	}
	return func() { stopFile(); stopFolder() }, nil
}

func (w *Watcher) watch(path string, kind int, watchedFor uint32, tell func(FolderEvent)) (stop func(), err error) {
	folder, err := openFor(path, kind)
	if err != nil {
		return nil, err
	}
	w.mu.Lock()
	defer w.mu.Unlock()
	if w.queue == nil {
		if w.queue, err = w.startQueue(); err != nil {
			_ = unix.Close(folder)
			return nil, err
		}
	}
	queue := w.queue
	event := unix.Kevent_t{Filter: unix.EVFILT_VNODE, Flags: unix.EV_ADD | unix.EV_CLEAR}
	event.Fflags = watchedFor | unix.NOTE_DELETE | unix.NOTE_RENAME | unix.NOTE_REVOKE
	unix.SetKevent(&event, folder, unix.EVFILT_VNODE, unix.EV_ADD|unix.EV_CLEAR)
	queue.folders[folder] = tell
	if _, err := unix.Kevent(queue.fd, []unix.Kevent_t{event}, nil, nil); err != nil {
		w.forget(queue, folder)
		return nil, fmt.Errorf("watching a folder: %w", err)
	}
	return sync.OnceFunc(func() {
		w.mu.Lock()
		defer w.mu.Unlock()
		w.forget(queue, folder)
	}), nil
}

func openFor(path string, kind int) (int, error) {
	for {
		// O_EVTONLY doesn't keep a disk from being ejected.
		folder, err := unix.Open(path, unix.O_EVTONLY|unix.O_CLOEXEC|unix.O_NONBLOCK|kind, 0)
		switch {
		case err == nil:
			return folder, nil
		case errors.Is(err, unix.EINTR):
			continue
		case errors.Is(err, unix.EMFILE):
			return 0, &LimitError{Setting: "kern.maxfilesperproc"}
		case errors.Is(err, unix.ENFILE):
			return 0, &LimitError{Setting: "kern.maxfiles"}
		default:
			return 0, fmt.Errorf("opening a folder to watch it: %w", err)
		}
	}
}

func (w *Watcher) startQueue() (*queue, error) {
	fd, err := unix.Kqueue()
	if err != nil {
		return nil, fmt.Errorf("opening a queue for folder changes: %w", err)
	}
	unix.CloseOnExec(fd)
	stopping := []unix.Kevent_t{{Ident: queueStops, Filter: unix.EVFILT_USER, Flags: unix.EV_ADD | unix.EV_CLEAR}}
	if _, err := unix.Kevent(fd, stopping, nil, nil); err != nil {
		_ = unix.Close(fd)
		return nil, fmt.Errorf("opening a queue for folder changes: %w", err)
	}
	started := &queue{fd: fd, folders: map[int]func(FolderEvent){}}
	go w.read(started)
	return started, nil
}

// forget needs the lock.
func (w *Watcher) forget(queue *queue, folder int) {
	delete(queue.folders, folder)
	_ = unix.Close(folder)
	if len(queue.folders) == 0 && w.queue == queue {
		w.queue = nil
		stopping := []unix.Kevent_t{{Ident: queueStops, Filter: unix.EVFILT_USER, Fflags: unix.NOTE_TRIGGER}}
		_, _ = unix.Kevent(queue.fd, stopping, nil, nil)
	}
}

func (w *Watcher) read(queue *queue) {
	defer func() { _ = unix.Close(queue.fd) }()
	events := make([]unix.Kevent_t, 64)
	for {
		count, err := unix.Kevent(queue.fd, nil, events, nil)
		if errors.Is(err, unix.EINTR) {
			continue
		}
		if err != nil {
			return
		}
		for _, event := range events[:count] {
			if event.Filter == unix.EVFILT_USER {
				return
			}
			w.mu.Lock()
			tell := queue.folders[int(event.Ident)] //nolint:gosec // G115: it's a file descriptor.
			w.mu.Unlock()
			if tell == nil {
				continue
			}
			if event.Fflags&(unix.NOTE_DELETE|unix.NOTE_RENAME|unix.NOTE_REVOKE) != 0 {
				tell(Gone)
			} else {
				tell(EntriesChanged)
			}
		}
	}
}
