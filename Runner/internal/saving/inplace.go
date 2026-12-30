package saving

import (
	"bytes"
	"errors"
	"fmt"
	"io"
	"os"

	"golang.org/x/sys/unix"

	"github.com/tjdraper/transom/Runner/internal/rope"
)

// ErrTorn is returned when writing in place failed partway, and the old bytes couldn't be put back.
// Finish can still finish it.
var ErrTorn = errors.New("the file was left partly written")

// InPlace writes data over old in the file itself. The caller has to have both kept somewhere, so
// Finish can finish it if the runner is killed.
func InPlace(path string, old, data rope.Rope, asRead Identity) (Identity, error) {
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
func writeOver(file *os.File, old, data rope.Rope) error {
	shared := min(old.Size(), data.Size())
	if data.Size() > shared {
		if err := writeAt(file, data.Slice(shared, data.Size()), shared); err != nil {
			return errors.Join(err, tornUnless(file.Truncate(old.Size())))
		}
	}
	err := writeAt(file, data.Slice(0, shared), 0)
	if err == nil {
		err = file.Truncate(data.Size())
	}
	if err == nil {
		err = file.Sync()
	}
	if err == nil {
		return nil
	}
	back := writeAt(file, old, 0)
	if back == nil {
		back = file.Truncate(old.Size())
	}
	if back == nil {
		back = file.Sync()
	}
	return errors.Join(err, tornUnless(back))
}

func writeAt(file *os.File, data rope.Rope, at int64) error {
	_, err := data.WriteTo(io.NewOffsetWriter(file, at))
	return err //nolint:wrapcheck // WriteRefusal reads it.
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
func Finish(path string, old, data rope.Rope) (bool, error) {
	file, err := os.OpenFile(path, os.O_RDWR|unix.O_NOFOLLOW, 0) //nolint:gosec // G304: the same.
	if err != nil {
		return false, err //nolint:wrapcheck // The same.
	}
	defer func() { _ = file.Close() }()
	info, err := file.Stat()
	if err != nil {
		return false, err //nolint:wrapcheck // The same.
	}
	if info.Size() > max(old.Size(), data.Size()) {
		return false, nil
	}
	isOld, isNew, isPartly, err := look(file, info.Size(), old, data)
	switch {
	case err != nil:
		return false, err
	case isNew:
		return true, nil
	case isOld, !isPartly:
		return false, nil
	}
	if err := writeAt(file, data, 0); err != nil {
		return false, err
	}
	if err := file.Truncate(data.Size()); err != nil {
		return false, err //nolint:wrapcheck // The same.
	}
	return true, file.Sync() //nolint:wrapcheck // The same.
}

// look reads a file that was being written, and says whether it's all old bytes, all new ones, or some
// of each. It goes byte by byte, since after a power cut any of the file's blocks can be the old ones.
func look(file *os.File, size int64, old, data rope.Rope) (isOld, isNew, isPartly bool, err error) {
	const atOnce = 1 << 20
	isOld, isNew, isPartly = size == old.Size(), size == data.Size(), size >= min(old.Size(), data.Size())
	left, before, after := make([]byte, atOnce), make([]byte, atOnce), make([]byte, atOnce)
	for at := int64(0); at < size && (isOld || isNew || isPartly); at += atOnce {
		count := min(atOnce, size-at)
		if _, err := file.ReadAt(left[:count], at); err != nil {
			return false, false, false, err //nolint:wrapcheck // The same.
		}
		// Past the end of either there's nothing to read, which isn't a failure.
		olds, _ := old.ReadAt(before[:count], at)
		news, _ := data.ReadAt(after[:count], at)
		isOld = isOld && bytes.Equal(left[:count], before[:olds])
		isNew = isNew && bytes.Equal(left[:count], after[:news])
		for i, b := range left[:count] {
			// The file's new end can be there before its bytes are.
			isKnown := (i < olds && b == before[i]) || (i < news && b == after[i]) || (i >= olds && b == 0)
			isPartly = isPartly && isKnown
		}
	}
	return isOld, isNew, isPartly, nil
}
