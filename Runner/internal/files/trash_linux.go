package files

import (
	"errors"
	"fmt"
	"io/fs"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"golang.org/x/sys/unix"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// desktopTrash is the trash that Linux desktops share, by freedesktop.org's Trash specification 1.0:
// https://specifications.freedesktop.org/trash-spec/latest/
type desktopTrash struct {
	home string
	user int
}

// findTrash finds none on a server with no desktop, where nobody would ever empty it.
func findTrash(home string) trash {
	folder := os.Getenv("XDG_DATA_HOME")
	if !filepath.IsAbs(folder) {
		folder = filepath.Join(home, ".local/share")
	}
	found := desktopTrash{home: filepath.Join(folder, "Trash"), user: os.Getuid()}
	if _, err := os.Stat(found.home); err == nil {
		return found
	}
	for _, sessions := range []string{"/usr/share/wayland-sessions", "/usr/share/xsessions"} {
		if entries, err := os.ReadDir(sessions); err == nil && len(entries) > 0 {
			return found
		}
	}
	return nil
}

func (t desktopTrash) take(path string) (string, error) {
	trashed, err := takeInto(t.home, path, path)
	if !errors.Is(err, syscall.EXDEV) {
		return trashed, err
	}
	// Each disk has its own, so nothing has to be copied.
	top, err := topOf(filepath.Dir(path))
	if err != nil {
		return "", err
	}
	relative, err := filepath.Rel(top, path)
	if err != nil {
		return "", protocol.NoTrash()
	}
	for _, folder := range []string{t.shared(top), filepath.Join(top, fmt.Sprintf(".Trash-%d", t.user))} {
		if folder == "" {
			continue
		}
		if trashed, err := takeInto(folder, path, relative); err == nil {
			return trashed, nil
		}
	}
	return "", protocol.NoTrash()
}

func (t desktopTrash) putBack(trashed, path string) error {
	if err := Rename(trashed, path); err != nil {
		return err
	}
	folder := filepath.Dir(filepath.Dir(trashed))
	// What's left would only be a record of nothing, which desktops leave out.
	_ = os.Remove(filepath.Join(folder, "info", filepath.Base(trashed)+".trashinfo"))
	return nil
}

// shared is a disk's own trash for every user, which the specification says to use only when it's
// sticky and not a link.
func (t desktopTrash) shared(top string) string {
	folder := filepath.Join(top, ".Trash")
	info, err := os.Lstat(folder)
	if err != nil || !info.IsDir() || info.Mode()&fs.ModeSticky == 0 {
		return ""
	}
	return filepath.Join(folder, fmt.Sprint(t.user))
}

// takeInto moves path into a trash folder, records where it was, and gives where it is now.
func takeInto(folder, path, was string) (string, error) {
	for _, name := range []string{"files", "info"} {
		if err := os.MkdirAll(filepath.Join(folder, name), 0o700); err != nil {
			return "", err //nolint:wrapcheck // WriteRefusal reads it.
		}
	}
	base := filepath.Base(path)
	stem, extension := base, filepath.Ext(base)
	if extension != base {
		stem = strings.TrimSuffix(base, extension)
	} else {
		extension = ""
	}
	name := base
	for i := 2; ; i++ {
		info := filepath.Join(folder, "info", name+".trashinfo")
		trashed := filepath.Join(folder, "files", name)
		err := writeInfo(info, was)
		if err == nil {
			err = renameWithoutReplacing(path, trashed)
			if err != nil {
				_ = os.Remove(info)
			}
		}
		if err == nil {
			return trashed, nil
		}
		if !errors.Is(err, fs.ErrExist) {
			return "", err
		}
		name = fmt.Sprintf("%s.%d%s", stem, i, extension)
	}
}

func writeInfo(path, was string) error {
	file, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600) //nolint:gosec // G304: it's in the trash.
	if err != nil {
		return err //nolint:wrapcheck // The same.
	}
	escaped := (&url.URL{Path: was}).EscapedPath()
	_, err = fmt.Fprintf(file, "[Trash Info]\nPath=%s\nDeletionDate=%s\n", escaped, time.Now().Format("2006-01-02T15:04:05"))
	if closed := file.Close(); err == nil {
		err = closed
	}
	if err != nil {
		_ = os.Remove(path)
	}
	return err //nolint:wrapcheck // The same.
}

// topOf finds the top folder of the disk that folder is on.
func topOf(folder string) (string, error) {
	var stat unix.Stat_t
	if err := unix.Stat(folder, &stat); err != nil {
		return "", err //nolint:wrapcheck // The same.
	}
	for {
		above := filepath.Dir(folder)
		var next unix.Stat_t
		if err := unix.Stat(above, &next); err != nil {
			return "", err //nolint:wrapcheck // The same.
		}
		if above == folder || next.Dev != stat.Dev {
			return folder, nil
		}
		folder = above
	}
}
