package saving

import (
	"bytes"
	"errors"
	"io/fs"
	"os"
	"strings"
	"syscall"

	"golang.org/x/sys/unix"
)

// keepDetails gives made the old file's owner, group, permissions, and extended attributes, which
// access lists are among. When the system won't allow all of it, the file has to be written in place.
func keepDetails(path string, made *os.File, info fs.FileInfo) error {
	old, ok := info.Sys().(*syscall.Stat_t)
	if !ok {
		return ErrInPlace
	}
	// The mode goes after the owner, since changing that clears part of it, and before the access list,
	// which shares its group bits.
	if made.Chown(int(old.Uid), int(old.Gid)) != nil || unix.Fchmod(int(made.Fd()), old.Mode&0o7777) != nil { //nolint:gosec // G115: a file descriptor fits in an int.
		return ErrInPlace
	}
	want, err := attributesOf(path)
	if err != nil {
		return ErrInPlace
	}
	has, err := attributesOf(made.Name())
	if err != nil {
		return ErrInPlace
	}
	for name, value := range want {
		if bytes.Equal(has[name], value) {
			continue
		}
		// Writing to a file drops its capabilities anyway.
		if unix.Setxattr(made.Name(), name, value, 0) != nil && name != "security.capability" {
			return ErrInPlace
		}
	}
	for name := range has {
		// The new file can have got an access list from its folder.
		if _, isWanted := want[name]; !isWanted && !strings.HasPrefix(name, "security.") && unix.Removexattr(made.Name(), name) != nil {
			return ErrInPlace
		}
	}
	return nil
}

func attributesOf(path string) (map[string][]byte, error) {
	attributes := map[string][]byte{}
	names := make([]byte, 64<<10)
	size, err := unix.Listxattr(path, names)
	if errors.Is(err, unix.ENOTSUP) {
		return attributes, nil
	}
	if err != nil {
		return nil, err //nolint:wrapcheck // Any failure means the same.
	}
	for name := range strings.SplitSeq(strings.TrimSuffix(string(names[:size]), "\x00"), "\x00") {
		if name == "" {
			continue
		}
		value := make([]byte, 64<<10)
		length, err := unix.Getxattr(path, name, value)
		if err != nil {
			return nil, err //nolint:wrapcheck // The same.
		}
		attributes[name] = value[:length]
	}
	return attributes, nil
}

func exchange(one, other string) error {
	return unix.Renameat2(unix.AT_FDCWD, one, unix.AT_FDCWD, other, unix.RENAME_EXCHANGE) //nolint:wrapcheck // WriteRefusal reads it.
}
