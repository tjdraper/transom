package saving

import (
	"bytes"
	"errors"
	"fmt"
	"os"

	"golang.org/x/sys/unix"
)

// ErrTorn is returned when writing in place failed partway, and the old bytes couldn't be put back.
// Finish can still finish it.
var ErrTorn = errors.New("the file was left partly written")

// InPlace writes data over old in the file itself. The caller has to have both kept somewhere, so
// Finish can finish it if the runner is killed.
func InPlace(path string, old, data []byte, asRead Identity) (Identity, error) {
	file, err := os.OpenFile(path, os.O_RDWR|unix.O_NOFOLLOW, 0) //nolint:gosec // G304: a client can name any file its user can write to.
	if err != nil {
		return Identity{}, err //nolint:wrapcheck // WriteRefusal reads it.
	}
	defer func() { _ = file.Close() }()
	info, err := file.Stat()
	if err != nil {
		return Identity{}, err //nolint:wrapcheck // The same.
	}
	if IdentityOf(info) != asRead {
		return Identity{}, ErrChanged
	}
	if err := writeOver(file, old, data); err != nil {
		return Identity{}, err
	}
	if info, err = file.Stat(); err != nil {
		return Identity{}, err //nolint:wrapcheck // The same.
	}
	return IdentityOf(info), nil
}

// writeOver adds what's past the old end first, since that's what fails on a full disk, and it's
// undone without touching the old bytes.
func writeOver(file *os.File, old, data []byte) error {
	shared := min(len(old), len(data))
	if len(data) > shared {
		if _, err := file.WriteAt(data[shared:], int64(shared)); err != nil {
			return errors.Join(err, tornUnless(file.Truncate(int64(len(old)))))
		}
	}
	_, err := file.WriteAt(data[:shared], 0)
	if err == nil {
		err = file.Truncate(int64(len(data)))
	}
	if err == nil {
		err = file.Sync()
	}
	if err == nil {
		return nil
	}
	_, back := file.WriteAt(old, 0)
	if back == nil {
		back = file.Truncate(int64(len(old)))
	}
	if back == nil {
		back = file.Sync()
	}
	return errors.Join(err, tornUnless(back))
}

func tornUnless(err error) error {
	if err == nil {
		return nil
	}
	return fmt.Errorf("%w: %w", ErrTorn, err)
}

// Finish finishes what InPlace had started when the runner was killed, and reports whether the file
// has data now. It leaves the file alone when that hadn't touched it, or when anything but the old and
// the new bytes is in it, which means that another program has written to it.
func Finish(path string, old, data []byte) (bool, error) {
	file, err := os.OpenFile(path, os.O_RDWR|unix.O_NOFOLLOW, 0) //nolint:gosec // G304: the same.
	if err != nil {
		return false, err //nolint:wrapcheck // The same.
	}
	defer func() { _ = file.Close() }()
	info, err := file.Stat()
	if err != nil {
		return false, err //nolint:wrapcheck // The same.
	}
	if info.Size() > int64(max(len(old), len(data))) {
		return false, nil
	}
	left := make([]byte, info.Size())
	if _, err := file.ReadAt(left, 0); err != nil {
		return false, err //nolint:wrapcheck // The same.
	}
	switch {
	case bytes.Equal(left, data):
		return true, nil
	case bytes.Equal(left, old), !isPartly(left, old, data):
		return false, nil
	}
	if _, err := file.WriteAt(data, 0); err != nil {
		return false, err //nolint:wrapcheck // The same.
	}
	if err := file.Truncate(int64(len(data))); err != nil {
		return false, err //nolint:wrapcheck // The same.
	}
	return true, file.Sync() //nolint:wrapcheck // The same.
}

// isPartly goes byte by byte, since after a power cut any of the file's blocks can be the old ones.
func isPartly(left, old, data []byte) bool {
	if len(left) < min(len(old), len(data)) {
		return false
	}
	for i, b := range left {
		isOld := i < len(old) && b == old[i]
		isNew := i < len(data) && b == data[i]
		// The file's new end can be there before its bytes are.
		isUnwritten := i >= len(old) && b == 0
		if !isOld && !isNew && !isUnwritten {
			return false
		}
	}
	return true
}
