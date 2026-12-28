package watching

import (
	"encoding/binary"
	"errors"
	"fmt"
	"os"
	"sync"

	"golang.org/x/sys/unix"
)

const (
	// A write is heard when the file is closed, so a log that's always being written wakes nobody.
	watchedFor = unix.IN_CREATE | unix.IN_DELETE | unix.IN_MOVED_FROM | unix.IN_MOVED_TO | unix.IN_CLOSE_WRITE |
		unix.IN_DELETE_SELF | unix.IN_MOVE_SELF | unix.IN_EXCL_UNLINK

	entriesChanged = unix.IN_CREATE | unix.IN_DELETE | unix.IN_MOVED_FROM | unix.IN_MOVED_TO
	gone           = unix.IN_DELETE_SELF | unix.IN_MOVE_SELF | unix.IN_IGNORED | unix.IN_UNMOUNT
)

// Watcher watches folders, for as many as ask, all with one inotify instance. The system allows each
// user only so many of those.
type Watcher struct {
	mu       sync.Mutex
	instance *instance

	// For tests, since the real limits belong to the whole computer.
	addWatch func(fd int, path string, mask uint32) (int, error)
}

// New makes a watcher with nothing to watch.
func New() *Watcher {
	return &Watcher{addWatch: unix.InotifyAddWatch}
}

// instance is open while there's anything to watch.
type instance struct {
	fd   int
	file *os.File
	// folders can hold several for one watch, since two paths can lead to the same folder.
	folders map[int32][]*watched
}

type watched struct {
	id   int32
	tell func(mask uint32, name string)
}

// Folder watches what's directly in the folder at path, until stop is called. It calls tell from one
// goroutine, which mustn't wait or call stop.
func (w *Watcher) Folder(path string, tell func(FolderEvent)) (stop func(), err error) {
	from, folder, err := w.watch(path, watchedFor, func(mask uint32, _ string) {
		switch {
		case mask&gone != 0:
			tell(Gone)
		case mask&(entriesChanged|unix.IN_Q_OVERFLOW) != 0:
			tell(EntriesChanged)
		}
	})
	if err != nil {
		return nil, err
	}
	return func() { w.unwatch(from, folder) }, nil
}

// watch adds to what a folder is already watched for, since the kernel has one watch for each folder.
func (w *Watcher) watch(path string, mask uint32, tell func(mask uint32, name string)) (*instance, *watched, error) {
	w.mu.Lock()
	defer w.mu.Unlock()
	if w.instance == nil {
		started, err := w.start()
		if err != nil {
			return nil, nil, err
		}
		w.instance = started
	}
	id, err := w.addWatch(w.instance.fd, path, mask|unix.IN_ONLYDIR|unix.IN_MASK_ADD)
	if err != nil {
		w.closeUnused(w.instance)
		if errors.Is(err, unix.ENOSPC) {
			return nil, nil, &LimitError{Setting: "fs.inotify.max_user_watches"}
		}
		return nil, nil, fmt.Errorf("watching a folder: %w", err)
	}
	folder := &watched{id: int32(id), tell: tell} //nolint:gosec // G115: the kernel's are 32 bits.
	w.instance.folders[folder.id] = append(w.instance.folders[folder.id], folder)
	return w.instance, folder, nil
}

func (w *Watcher) start() (*instance, error) {
	fd, err := unix.InotifyInit1(unix.IN_CLOEXEC | unix.IN_NONBLOCK)
	if errors.Is(err, unix.EMFILE) {
		return nil, &LimitError{Setting: "fs.inotify.max_user_instances"}
	}
	if err != nil {
		return nil, fmt.Errorf("starting to watch folders: %w", err)
	}
	started := &instance{fd: fd, file: os.NewFile(uintptr(fd), "inotify"), folders: map[int32][]*watched{}} //nolint:gosec // G115: it's a file descriptor.
	go w.read(started)
	return started, nil
}

func (w *Watcher) unwatch(from *instance, folder *watched) {
	w.mu.Lock()
	defer w.mu.Unlock()
	sharing := from.folders[folder.id]
	var kept []*watched
	for _, other := range sharing {
		if other != folder {
			kept = append(kept, other)
		}
	}
	if len(kept) == len(sharing) {
		return
	}
	if len(kept) > 0 {
		from.folders[folder.id] = kept
		return
	}
	delete(from.folders, folder.id)
	if !w.closeUnused(from) {
		_, _ = unix.InotifyRmWatch(from.fd, uint32(folder.id)) //nolint:gosec // G115: the kernel wants its own number back.
	}
}

// closeUnused needs the lock.
func (w *Watcher) closeUnused(from *instance) bool {
	if len(from.folders) > 0 {
		return false
	}
	if w.instance == from {
		w.instance = nil
		_ = from.file.Close()
	}
	return true
}

func (w *Watcher) read(from *instance) {
	buffer := make([]byte, 64<<10)
	for {
		count, err := from.file.Read(buffer)
		if err != nil {
			return
		}
		for rest := buffer[:count]; len(rest) >= unix.SizeofInotifyEvent; {
			id := int32(binary.NativeEndian.Uint32(rest)) //nolint:gosec // G115: it's -1 when events were dropped.
			mask := binary.NativeEndian.Uint32(rest[4:])
			end := unix.SizeofInotifyEvent + int(binary.NativeEndian.Uint32(rest[12:]))
			name := unix.ByteSliceToString(rest[unix.SizeofInotifyEvent:end])
			rest = rest[end:]
			for _, folder := range w.concerned(from, id, mask) {
				folder.tell(mask, name)
			}
		}
	}
}

func (w *Watcher) concerned(from *instance, id int32, mask uint32) []*watched {
	w.mu.Lock()
	defer w.mu.Unlock()
	if mask&unix.IN_Q_OVERFLOW != 0 {
		var all []*watched
		for _, sharing := range from.folders {
			all = append(all, sharing...)
		}
		return all
	}
	folders := from.folders[id]
	if mask&unix.IN_IGNORED != 0 {
		// The kernel has dropped the watch already.
		delete(from.folders, id)
		w.closeUnused(from)
	}
	return folders
}

// IsWatching reports whether anything is watched.
func (w *Watcher) IsWatching() bool {
	w.mu.Lock()
	defer w.mu.Unlock()
	return w.instance != nil
}
