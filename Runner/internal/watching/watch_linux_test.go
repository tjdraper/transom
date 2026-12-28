package watching

import (
	"errors"
	"path/filepath"
	"strings"
	"testing"

	"golang.org/x/sys/unix"
)

func TestTheSystemsLimitIsNamedAndGivenBack(t *testing.T) {
	// Arrange
	top := project(t)
	watcher := New()
	left := 2 + strings.Count(top, "/")
	watcher.addWatch = func(fd int, path string, mask uint32) (int, error) {
		if left == 0 {
			return -1, unix.ENOSPC
		}
		left--
		return unix.InotifyAddWatch(fd, path, mask)
	}
	changes := make(chan TreeChange, 100)

	// Act
	stop, err := watcher.Tree(top, finderFor(t, top), func(change TreeChange) { changes <- change })
	must(t, err)
	change := <-changes
	stop()
	_, refused := watcher.Folder(filepath.Join(top, "src"), func(FolderEvent) {})

	// Assert
	if change.Event != GaveUp || change.Limit == nil || change.Limit.Setting != "fs.inotify.max_user_watches" {
		t.Errorf("the tree said %+v", change)
	}
	var limit *LimitError
	if !errors.As(refused, &limit) || limit.Setting != "fs.inotify.max_user_watches" {
		t.Errorf("the folder got %v", refused)
	}
	if watcher.instance != nil {
		t.Error("it's still holding what it took")
	}
}

func TestLosingTrackLooksAtTheWholeProjectAgain(t *testing.T) {
	// Arrange
	top := project(t)
	watcher := New()
	tree := watchTree(t, watcher, top)

	// Act
	watcher.mu.Lock()
	from := watcher.instance
	watcher.mu.Unlock()
	for _, folder := range watcher.concerned(from, -1, unix.IN_Q_OVERFLOW) {
		folder.tell(unix.IN_Q_OVERFLOW, "")
	}

	// Assert
	tree.expect(Below, top)
	write(t, filepath.Join(top, "src/deep/a"), "")
	tree.expect(InFolder, filepath.Join(top, "src/deep"))
}
