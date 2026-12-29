package files

import (
	"errors"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"syscall"

	"golang.org/x/sys/unix"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

func renameWithoutReplacing(from, to string) error {
	return unix.Renameat2(unix.AT_FDCWD, from, unix.AT_FDCWD, to, unix.RENAME_NOREPLACE) //nolint:wrapcheck // WriteRefusal reads it.
}

// copyTo copies a file, a link, or a folder with everything in it.
func copyTo(from, to string) error {
	info, err := os.Lstat(from)
	if err != nil {
		return err //nolint:wrapcheck // WriteRefusal reads it.
	}
	switch {
	case info.IsDir():
		return copyFolder(from, to, info)
	case info.Mode()&fs.ModeSymlink != 0:
		target, err := os.Readlink(from)
		if err != nil {
			return err //nolint:wrapcheck // The same.
		}
		return os.Symlink(target, to) //nolint:wrapcheck // The same.
	case info.Mode().IsRegular():
		return copyFile(from, to, info)
	default:
		return protocol.Unreadable("wrongKind", "Only files, folders, and links can be copied.")
	}
}

func copyFolder(from, to string, info fs.FileInfo) error {
	// It has to be writable until everything's in it.
	if err := os.Mkdir(to, 0o700); err != nil {
		return err //nolint:wrapcheck // The same.
	}
	entries, err := os.ReadDir(from)
	if err != nil {
		return err //nolint:wrapcheck // The same.
	}
	for _, entry := range entries {
		if err := copyTo(filepath.Join(from, entry.Name()), filepath.Join(to, entry.Name())); err != nil {
			return err
		}
	}
	return copyDetails(from, to, info)
}

func copyFile(from, to string, info fs.FileInfo) error {
	source, err := os.OpenFile(from, os.O_RDONLY|unix.O_NOFOLLOW, 0) //nolint:gosec // G304: a client can name any file its user can read.
	if err != nil {
		return err //nolint:wrapcheck // The same.
	}
	defer func() { _ = source.Close() }()
	target, err := os.OpenFile(to, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600) //nolint:gosec // G304: the same.
	if err != nil {
		return err //nolint:wrapcheck // The same.
	}
	// On a disk that can, this shares the file's blocks.
	_, err = io.Copy(target, source)
	if closed := target.Close(); err == nil {
		err = closed
	}
	if err != nil {
		return err //nolint:wrapcheck // The same.
	}
	return copyDetails(from, to, info)
}

func copyDetails(from, to string, info fs.FileInfo) error {
	if err := copyAttributes(from, to); err != nil {
		return err
	}
	if err := os.Chmod(to, info.Mode().Perm()); err != nil {
		return err //nolint:wrapcheck // The same.
	}
	return os.Chtimes(to, info.ModTime(), info.ModTime()) //nolint:wrapcheck // The same.
}

// copyAttributes copies what it's allowed to. Access lists are among them.
func copyAttributes(from, to string) error {
	size, err := unix.Listxattr(from, nil)
	if errors.Is(err, unix.ENOTSUP) || size <= 0 {
		return nil
	}
	names := make([]byte, size)
	if size, err = unix.Listxattr(from, names); err != nil {
		return err //nolint:wrapcheck // The same.
	}
	for start := 0; start < size; {
		name := unix.ByteSliceToString(names[start:size])
		start += len(name) + 1
		value := make([]byte, 64<<10)
		length, err := unix.Getxattr(from, name, value)
		if err != nil {
			continue
		}
		err = unix.Setxattr(to, name, value[:length], 0)
		if err != nil && !errors.Is(err, unix.EPERM) && !errors.Is(err, unix.EACCES) && !errors.Is(err, unix.ENOTSUP) {
			return err //nolint:wrapcheck // The same.
		}
	}
	return nil
}

// Numbers are what the system knows a file by, and when anything about it last changed.
func Numbers(info fs.FileInfo) (device, file, changed int64) {
	stat, ok := info.Sys().(*syscall.Stat_t)
	if !ok {
		return 0, 0, 0
	}
	return int64(stat.Dev), int64(stat.Ino), stat.Ctim.Nano() //nolint:gosec // G115: only compared.
}
