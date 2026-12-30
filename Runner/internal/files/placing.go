package files

import (
	"errors"
	"io/fs"
	"os"
	"path/filepath"

	"golang.org/x/sys/unix"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// make has write make something beside path, and then puts it in place.
func (f *Files) make(path string, how protocol.Placing, write func(partial string) error) error {
	// A copy that takes long shouldn't be made only to be refused.
	if _, err := os.Lstat(path); err == nil && how.Replace == "" {
		return fs.ErrExist
	}
	partial, forget, err := f.claim(filepath.Dir(path))
	if err != nil {
		return err
	}
	defer forget()
	err = write(partial)
	if err == nil {
		err = f.place(partial, path, how)
	}
	if err != nil {
		_ = os.RemoveAll(partial)
	}
	return err
}

// place moves what's at partial to path. Whatever goes wrong, it's still at partial.
func (f *Files) place(partial, path string, how protocol.Placing) error {
	refusal := f.withoutEdits(path, func() *protocol.Error { return f.refusal(path, f.placeNow(partial, path, how)) })
	switch {
	case refusal == nil:
		return nil
	case refusal.Code == protocol.CodeHasUnsavedEdits && how.Replace == "":
		// The file may be missing, and only its edits there.
		return protocol.AlreadyExists()
	default:
		return refusal
	}
}

// placeNow has what it replaces in the trash first, and puts it back when the move fails.
func (f *Files) placeNow(partial, path string, how protocol.Placing) error {
	trashed := ""
	if how.Replace != "" {
		there, err := os.Lstat(path)
		switch {
		case errors.Is(err, fs.ErrNotExist):
		case err != nil:
			return err //nolint:wrapcheck // WriteRefusal reads it.
		case RevisionOf(there) != how.Replace:
			return protocol.OutOfDate()
		case isTooMuch(path, f.access.Home):
			return protocol.InvalidParams()
		case how.Permanently:
			return replaceForGood(partial, path, there)
		case f.trash == nil:
			return protocol.NoTrash()
		default:
			if trashed, err = f.trash.take(path); err != nil {
				return err
			}
		}
	}
	if err := Rename(partial, path); err != nil {
		if trashed != "" {
			err = errors.Join(err, f.trash.putBack(trashed, path))
		}
		return err
	}
	f.groups.add(how.GroupID, path, trashed)
	return nil
}

// replaceForGood never replaces a folder, since a copy that stops halfway would leave neither.
func replaceForGood(partial, path string, there fs.FileInfo) error {
	made, err := os.Lstat(partial)
	if err != nil {
		return err //nolint:wrapcheck // The same.
	}
	if there.IsDir() || made.IsDir() {
		return protocol.NoTrash()
	}
	return unix.Rename(partial, path) //nolint:wrapcheck // The same.
}
