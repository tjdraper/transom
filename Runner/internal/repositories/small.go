package repositories

import (
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"syscall"
)

// largestSmall is more than any file that sets something up needs.
const largestSmall = 4 << 20

var errNotSmall = errors.New("it isn't a small, ordinary file")

// ReadSmall reads a file that sets something up. A repository can put anything in its place, such as
// a pipe that would never end.
func ReadSmall(path string) ([]byte, error) {
	return readUpTo(path, 0, largestSmall)
}

// largestIndex is more than the index of any repository that fits in memory as a project.
const largestIndex = 1 << 30

// ReadIndex reads Git's list of the files it knows.
func (r Repository) ReadIndex() ([]byte, error) {
	return readUpTo(filepath.Join(r.Own, "index"), 0, largestIndex)
}

// ReadSmallUnlinked refuses a symlink too, as Git does for the .gitignore and .gitattributes files
// in a repository.
func ReadSmallUnlinked(path string) ([]byte, error) {
	return readUpTo(path, syscall.O_NOFOLLOW, largestSmall)
}

func readUpTo(path string, flags int, limit int64) ([]byte, error) {
	// Without O_NONBLOCK, opening a pipe waits for someone to write to it.
	file, err := os.OpenFile(path, os.O_RDONLY|syscall.O_NONBLOCK|flags, 0) //nolint:gosec // G304: any path a repository can name is only read.
	if err != nil {
		return nil, fmt.Errorf("reading a repository's settings: %w", err)
	}
	defer func() { _ = file.Close() }()
	info, err := file.Stat()
	if err != nil {
		return nil, fmt.Errorf("reading a repository's settings: %w", err)
	}
	if !info.Mode().IsRegular() || info.Size() > limit {
		return nil, errNotSmall
	}
	text, err := io.ReadAll(io.LimitReader(file, limit))
	if err != nil {
		return nil, fmt.Errorf("reading a repository's settings: %w", err)
	}
	return text, nil
}
