// Package files changes and reads the files on the runner's computer, for the file tree. None of its
// changes ever replaces something that's there.
package files

import (
	"context"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"syscall"

	"golang.org/x/sys/unix"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// Files answers the requests that start with files/.
type Files struct {
	access *access.Access
	trash  trash
}

// New makes one for the user that access is for.
func New(reached *access.Access) *Files {
	return &Files{access: reached, trash: findTrash(reached.Home)}
}

// HasTrash reports whether deleting can move things to a trash.
func (f *Files) HasTrash() bool {
	return f.trash != nil
}

// Create makes a file or a folder, and any folders missing above it.
func (f *Files) Create(ctx context.Context, asked protocol.CreateFile) *protocol.Error {
	if !isUsable(asked.Path) || (asked.Kind != "file" && asked.Kind != "folder") {
		return protocol.InvalidParams()
	}
	path := filepath.Clean(asked.Path)
	if refusal := f.access.Reach(ctx, path); refusal != nil {
		return refusal
	}
	//nolint:gosec // G301: a project's files get the modes the user's own programs would give them.
	err := os.MkdirAll(filepath.Dir(path), 0o777)
	if err == nil && asked.Kind == "folder" {
		err = os.Mkdir(path, 0o777) //nolint:gosec // G301: the same.
	} else if err == nil {
		var made *os.File
		//nolint:gosec // G302, G304: the same, and a client can name any path its user can write to.
		if made, err = os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o666); err == nil {
			err = made.Close()
		}
	}
	return f.refusal(path, err)
}

// Move renames or moves something. A link is moved, not what it leads to.
func (f *Files) Move(ctx context.Context, asked protocol.FromTo) *protocol.Error {
	from, to, refusal := f.reachBoth(ctx, asked)
	if refusal != nil {
		return refusal
	}
	err := Rename(from, to)
	if errors.Is(err, fs.ErrExist) && isOnlyCase(from, to) {
		err = unix.Rename(from, to)
	}
	return f.refusal(to, err)
}

// Duplicate copies what's on disk.
func (f *Files) Duplicate(ctx context.Context, asked protocol.FromTo) *protocol.Error {
	from, to, refusal := f.reachBoth(ctx, asked)
	if refusal != nil {
		return refusal
	}
	return f.refusal(to, duplicate(from, to))
}

func (f *Files) reachBoth(ctx context.Context, asked protocol.FromTo) (from, to string, refusal *protocol.Error) {
	if !isUsable(asked.From) || !isUsable(asked.To) {
		return "", "", protocol.InvalidParams()
	}
	from, to = filepath.Clean(asked.From), filepath.Clean(asked.To)
	if from != to && strings.HasPrefix(to, strings.TrimSuffix(from, "/")+"/") {
		// Nothing can go inside itself.
		return "", "", protocol.InvalidParams()
	}
	for _, path := range []string{from, to} {
		if refusal := f.access.Reach(ctx, path); refusal != nil {
			return "", "", refusal
		}
	}
	if _, err := os.Lstat(from); err != nil {
		return "", "", f.access.Refusal(from, err)
	}
	return from, to, nil
}

// Delete moves things to the trash, or deletes them for good.
func (f *Files) Delete(ctx context.Context, asked protocol.DeleteFiles) (protocol.DeleteFilesResult, *protocol.Error) {
	result := protocol.DeleteFilesResult{Files: []protocol.FileOutcome{}}
	for _, path := range asked.Paths {
		if !isUsable(path) || isTooMuch(path, f.access.Home) {
			return result, protocol.InvalidParams()
		}
	}
	if !asked.Permanently && f.trash == nil {
		return result, protocol.NoTrash()
	}
	for _, path := range asked.Paths {
		outcome := protocol.FileOutcome{Path: path}
		outcome.Error = f.delete(ctx, filepath.Clean(path), asked.Permanently)
		result.Files = append(result.Files, outcome)
	}
	return result, nil
}

func (f *Files) delete(ctx context.Context, path string, permanently bool) *protocol.Error {
	if refusal := f.access.Reach(ctx, path); refusal != nil {
		return refusal
	}
	if _, err := os.Lstat(path); err != nil {
		return f.access.Refusal(path, err)
	}
	if permanently {
		return f.refusal(path, os.RemoveAll(path))
	}
	return f.refusal(path, f.trash.take(path))
}

func (f *Files) refusal(path string, err error) *protocol.Error {
	if err == nil {
		return nil
	}
	return f.access.WriteRefusal(path, err)
}

// trash is where the system keeps deleted files. One that a disk has none of gets NoTrash.
type trash interface {
	take(path string) error
}

func isUsable(path string) bool {
	return filepath.IsAbs(path) && !strings.ContainsRune(path, 0)
}

// isTooMuch is for what nobody means to delete: their home folder, or anything it's in.
func isTooMuch(path, home string) bool {
	return holds(filepath.Clean(path), filepath.Clean(home))
}

func holds(folder, path string) bool {
	return path == folder || strings.HasPrefix(path, strings.TrimSuffix(folder, "/")+"/")
}

// isOnlyCase reports whether from and to are one file on a disk that ignores case, so nothing would
// be replaced. Two names for one file can also both be there, as hard links.
func isOnlyCase(from, to string) bool {
	one, err := os.Lstat(from)
	if err != nil {
		return false
	}
	other, err := os.Lstat(to)
	if err != nil || !os.SameFile(one, other) || filepath.Dir(from) != filepath.Dir(to) {
		return false
	}
	entries, err := os.ReadDir(filepath.Dir(to))
	if err != nil {
		return false
	}
	for _, entry := range entries {
		if entry.Name() == filepath.Base(to) {
			return false
		}
	}
	return true
}

// Rename never replaces anything, and copies when to is on another disk.
func Rename(from, to string) error {
	err := renameWithoutReplacing(from, to)
	switch {
	case errors.Is(err, syscall.EXDEV):
		if err := duplicate(from, to); err != nil {
			return err
		}
		return os.RemoveAll(from) //nolint:wrapcheck // WriteRefusal reads it.
	case errors.Is(err, syscall.ENOTSUP), errors.Is(err, syscall.EINVAL), errors.Is(err, syscall.ENOSYS):
		return claimAndRename(from, to)
	default:
		return err
	}
}

// claimAndRename is for a disk that can't rename without replacing, such as some network ones. It
// makes something empty of its own at to, so that's all the rename can replace.
func claimAndRename(from, to string) error {
	info, err := os.Lstat(from)
	if err != nil {
		return err //nolint:wrapcheck // WriteRefusal reads it.
	}
	if info.IsDir() {
		err = os.Mkdir(to, 0o700)
	} else {
		var claimed *os.File
		//nolint:gosec // G304: a client can name any path its user can write to.
		if claimed, err = os.OpenFile(to, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600); err == nil {
			err = claimed.Close()
		}
	}
	if err != nil {
		return err //nolint:wrapcheck // The same.
	}
	// os.Rename refuses any folder at to, even an empty one.
	if err := unix.Rename(from, to); err != nil {
		_ = os.Remove(to)
		return err //nolint:wrapcheck // The same.
	}
	return nil
}
