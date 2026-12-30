// Package saving writes a file's new bytes so that its old ones or its new ones are there whenever the
// runner is killed, and so that another program's change is never written over unseen.
package saving

import (
	"crypto/rand"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"strings"

	"golang.org/x/sys/unix"

	"github.com/tjdraper/transom/Runner/internal/files"
	"github.com/tjdraper/transom/Runner/internal/rope"
)

var (
	// ErrChanged is returned when the file isn't as it was read, or something is there now. Nothing was
	// written.
	ErrChanged = errors.New("the file has changed")

	// ErrInPlace is returned when putting another file in this one's place would do harm, so it has to
	// be written in place. Nothing was written.
	ErrInPlace = errors.New("the file has to be written in place")
)

const partialPrefix = ".transom-"

// Identity tells a file from another, and from itself with other bytes. Renaming a file doesn't change
// it.
type Identity struct {
	Inode    int64 `json:"inode"`
	Modified int64 `json:"modified"`
	Size     int64 `json:"size"`
}

// IdentityOf is the identity of a file that was looked at.
func IdentityOf(info fs.FileInfo) Identity {
	_, inode, _ := files.Numbers(info)
	return Identity{Inode: inode, Modified: info.ModTime().UnixNano(), Size: info.Size()}
}

// IsPartial reports whether a path is one that Replace or Make writes to first.
func IsPartial(path string) bool {
	return strings.HasPrefix(filepath.Base(path), partialPrefix)
}

func partialFor(path string) string {
	return filepath.Join(filepath.Dir(path), partialPrefix+rand.Text()[:10])
}

// IsWritable reports whether the runner's user can write to what's at path.
func IsWritable(path string) bool {
	return unix.Faccessat(unix.AT_FDCWD, path, unix.W_OK, unix.AT_EACCESS) == nil
}

// Replace writes data to a new file with everything else about the old one, and swaps the two. claim
// is told the new file's path before it's made, so what a killed runner left can be deleted. It gives
// the identity of what it wrote, since another program can write to the file straight after.
//
// The old file is still open in old. A program that had opened it before the swap can write to it
// after, and that's in no other place. The caller closes it.
func Replace(path string, data rope.Rope, asRead Identity, claim func(partial string)) (made Identity, old *os.File, err error) {
	info, err := os.Lstat(path)
	switch {
	case errors.Is(err, fs.ErrNotExist):
		return Identity{}, nil, ErrChanged
	case err != nil:
		return Identity{}, nil, err //nolint:wrapcheck // WriteRefusal reads it.
	case !info.Mode().IsRegular() || IdentityOf(info) != asRead:
		return Identity{}, nil, ErrChanged
	case !IsWritable(path):
		// Swapping would get around the file's own permissions.
		return Identity{}, nil, unix.EACCES
	case linksTo(info) > 1:
		return Identity{}, nil, ErrInPlace
	}
	partial := partialFor(path)
	claim(partial)
	made, err = writePartial(partial, data, 0o600, func(made *os.File) error { return keepDetails(path, made, info) })
	if err != nil {
		return Identity{}, nil, err
	}
	old, err = os.Open(path) //nolint:gosec // G304: a client can name any file its user can write to.
	if err != nil {
		_ = os.Remove(partial)
		return Identity{}, nil, err //nolint:wrapcheck // The same.
	}
	if err := swap(partial, path, asRead, made); err != nil {
		if is(partial, made) {
			_ = os.Remove(partial)
		}
		_ = old.Close()
		return Identity{}, nil, err
	}
	return made, old, syncFolder(filepath.Dir(path))
}

// Make writes data to a file that isn't there, and makes any folders missing above it.
func Make(path string, data rope.Rope, claim func(partial string)) (Identity, error) {
	//nolint:gosec // G301: a project's files get the modes the user's own programs would give them.
	if err := os.MkdirAll(filepath.Dir(path), 0o777); err != nil {
		return Identity{}, err //nolint:wrapcheck // WriteRefusal reads it.
	}
	partial := partialFor(path)
	claim(partial)
	made, err := writePartial(partial, data, 0o666, func(*os.File) error { return nil })
	if errors.Is(err, ErrInPlace) {
		return Identity{}, unix.EACCES
	}
	if err != nil {
		return Identity{}, err
	}
	if err := files.Rename(partial, path); err != nil {
		_ = os.Remove(partial)
		if errors.Is(err, fs.ErrExist) {
			return Identity{}, ErrChanged
		}
		return Identity{}, err //nolint:wrapcheck // The same.
	}
	return made, syncFolder(filepath.Dir(path))
}

func writePartial(partial string, data rope.Rope, mode fs.FileMode, finish func(*os.File) error) (Identity, error) {
	made, err := os.OpenFile(partial, os.O_RDWR|os.O_CREATE|os.O_EXCL, mode) //nolint:gosec // G304: beside a file the user named.
	if errors.Is(err, fs.ErrPermission) {
		// The folder can't be written to, though the file may be.
		return Identity{}, ErrInPlace
	}
	if err != nil {
		return Identity{}, err //nolint:wrapcheck // The same.
	}
	_, err = data.WriteTo(made)
	if err == nil {
		err = finish(made)
	}
	if err == nil {
		err = made.Sync()
	}
	var info fs.FileInfo
	if err == nil {
		info, err = made.Stat()
	}
	if closed := made.Close(); err == nil {
		err = closed
	}
	if err != nil {
		_ = os.Remove(partial)
		return Identity{}, err //nolint:wrapcheck // The same.
	}
	return IdentityOf(info), nil
}

// swap leaves nothing at partial, unless it fails. The old file is looked at once more after it's out
// of the way, so a change made just before isn't missed.
func swap(partial, path string, asRead, made Identity) error {
	// Looking first keeps the new text from being seen at path for a moment when it can't stay.
	if !is(path, asRead) {
		return ErrChanged
	}
	err := exchange(partial, path)
	if errors.Is(err, unix.ENOTSUP) || errors.Is(err, unix.EINVAL) || errors.Is(err, unix.ENOSYS) {
		// Such as a network disk. Having just looked is the best that can be done there.
		return os.Rename(partial, path) //nolint:wrapcheck // WriteRefusal reads it.
	}
	if errors.Is(err, fs.ErrNotExist) {
		return ErrChanged
	}
	if errors.Is(err, unix.EBUSY) {
		// Something is mounted on it here.
		return ErrInPlace
	}
	if err != nil {
		return err
	}
	if is(partial, asRead) {
		return os.Remove(partial) //nolint:wrapcheck // The same.
	}
	if err := exchange(partial, path); err != nil {
		return err
	}
	if !is(partial, made) {
		// Another program wrote to it in between, and that's here now. Neither text may go, so this one
		// is left where a person finds it.
		if err := os.Rename(partial, path+".kept-"+rand.Text()[:6]); err != nil {
			return err //nolint:wrapcheck // The same.
		}
	}
	return ErrChanged
}

func is(path string, wanted Identity) bool {
	info, err := os.Lstat(path)
	return err == nil && IdentityOf(info) == wanted
}

func syncFolder(path string) error {
	folder, err := os.Open(path) //nolint:gosec // G304: the same.
	if err != nil {
		// One that can be written to and not listed can't be flushed.
		return nil //nolint:nilerr // The same.
	}
	defer func() { _ = folder.Close() }()
	if err := folder.Sync(); err != nil && !errors.Is(err, unix.EINVAL) && !errors.Is(err, unix.ENOTSUP) {
		return err //nolint:wrapcheck // The same.
	}
	return nil
}
