package service

import (
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"

	"golang.org/x/sys/unix"
)

// ErrAlreadyRunning is returned when another runner has the data folder.
var ErrAlreadyRunning = errors.New("the runner is already running")

// lockFolder makes this the only runner using a data folder, until the file it returns is closed.
// The system drops the lock when the process ends, however it ends.
func lockFolder(folder string) (*os.File, error) {
	file, err := os.OpenFile(filepath.Join(folder, "runner.lock"), os.O_RDWR|os.O_CREATE, 0o600) //nolint:gosec // G304: the runner's own data folder.
	if err != nil {
		return nil, fmt.Errorf("opening the runner's lock: %w", withoutPath(err))
	}
	if err := unix.Flock(int(file.Fd()), unix.LOCK_EX|unix.LOCK_NB); err != nil { //nolint:gosec // G115: a file descriptor fits in an int.
		_ = file.Close()
		if errors.Is(err, unix.EWOULDBLOCK) {
			return nil, ErrAlreadyRunning
		}
		return nil, fmt.Errorf("locking the runner's data folder: %w", err)
	}
	return file, nil
}

// withoutPath leaves the path out of a system error, since it ends up in the log.
func withoutPath(err error) error {
	var path *fs.PathError
	if errors.As(err, &path) {
		return path.Err
	}
	return err
}
