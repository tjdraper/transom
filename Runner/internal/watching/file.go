package watching

import (
	"os"
	"path/filepath"
	"sync"
)

// File watches one file, whether or not it's there, until stop is called. It calls tell from a
// goroutine of its own whenever anything may have happened to the file, and once at the start. tell
// can wait, and mustn't call stop. When the system won't watch any more, refused hears of it, and the
// file is watched again only when something else is.
func (w *Watcher) File(path string, tell func(), refused func(error)) (stop func()) {
	stopping := make(chan struct{})
	go func() {
		for {
			changed := make(chan struct{}, 1)
			hear := func() {
				select {
				case changed <- struct{}{}:
				default:
				}
			}
			unwatch, isGone, err := w.near(path, hear)
			if isGone {
				continue
			}
			if err != nil {
				refused(err)
				tell()
				<-stopping
				return
			}
			// It's looked at once it's watched, so nothing in between is missed.
			tell()
			select {
			case <-changed:
				unwatch()
			case <-stopping:
				unwatch()
				return
			}
		}
	}()
	return sync.OnceFunc(func() { close(stopping) })
}

// near watches the file, or the nearest folder that's there above a missing one. It reports isGone
// when that went away meanwhile.
func (w *Watcher) near(path string, tell func()) (stop func(), isGone bool, err error) {
	folder := filepath.Dir(path)
	if isFolder(folder) {
		stop, err = w.fileIn(folder, filepath.Base(path), tell)
		return stop, err != nil && !IsLimit(err) && !isFolder(folder), err
	}
	missing := folder
	for !isFolder(folder) && folder != filepath.Dir(folder) {
		missing, folder = folder, filepath.Dir(folder)
	}
	stop, err = w.Folder(folder, func(FolderEvent) { tell() })
	if err != nil {
		return nil, !IsLimit(err) && !isFolder(folder), err
	}
	if isFolder(missing) {
		// It came back before its folder was watched.
		stop()
		return nil, true, nil
	}
	return stop, false, nil
}

func isFolder(path string) bool {
	info, err := os.Stat(path)
	return err == nil && info.IsDir()
}
