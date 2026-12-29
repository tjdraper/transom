package access

import (
	"context"
	"os"
	"path/filepath"
	"strings"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// Where System Settings lets Transom into a folder.
const (
	filesAndFolders = "Privacy & Security > Files and Folders"
	fullDiskAccess  = "Privacy & Security > Full Disk Access"
)

// guard is a folder macOS asks about before letting a program in, and where to allow it.
type guard struct {
	folder  string
	setting string
}

// guardOf finds the folder macOS asks about that path is in, by its name or by where its links lead.
func guardOf(home, path string) (guard, bool) {
	if found, ok := guardNamed(home, path); ok {
		return found, true
	}
	resolved, err := filepath.EvalSymlinks(path)
	if err != nil {
		return guard{}, false
	}
	return guardNamed(home, resolved)
}

func guardNamed(home, path string) (guard, bool) {
	for _, name := range []string{"Desktop", "Documents", "Downloads", "Library/Mobile Documents"} {
		if folder := filepath.Join(home, name); isInside(folder, path) {
			return guard{folder: folder, setting: filesAndFolders}, true
		}
	}
	// Everything else under /Volumes is another disk, or one on the network.
	if parts := strings.SplitN(filepath.Clean(path), "/", 4); len(parts) >= 3 && strings.EqualFold(parts[1], "Volumes") {
		return guard{folder: "/" + parts[1] + "/" + parts[2], setting: filesAndFolders}, true
	}
	return guard{}, false
}

// isInside ignores case, as a Mac's disk usually does.
func isInside(folder, path string) bool {
	path = filepath.Clean(path)
	return len(path) >= len(folder) && strings.EqualFold(path[:len(folder)], folder) &&
		(len(path) == len(folder) || path[len(folder)] == '/')
}

// GuardedFolder is the folder macOS asks about that opening path goes into, or empty.
func (a *Access) GuardedFolder(path string) string {
	if !a.IsMac {
		return ""
	}
	found, _ := guardOf(a.Home, path)
	return found.folder
}

// AsksMore reports whether opening path could make macOS ask about a folder that opening reached
// wouldn't.
func (a *Access) AsksMore(path, reached string) bool {
	if !a.IsMac {
		return false
	}
	allowed := a.guardsOf(reached)
	for folder := range a.guardsOf(path) {
		if !allowed[folder] {
			return true
		}
	}
	return false
}

// guardsOf are the guarded folders that path is in by its name, and by where its links lead, even if
// it isn't there.
func (a *Access) guardsOf(path string) map[string]bool {
	found := map[string]bool{}
	missing, there := "", filepath.Clean(path)
	resolved, err := filepath.EvalSymlinks(there)
	for err != nil && there != filepath.Dir(there) {
		missing, there = filepath.Join(filepath.Base(there), missing), filepath.Dir(there)
		resolved, err = filepath.EvalSymlinks(there)
	}
	for _, name := range []string{path, filepath.Join(resolved, missing)} {
		if guarded, ok := guardNamed(a.Home, name); ok {
			found[strings.ToLower(guarded.folder)] = true
		}
	}
	return found
}

// IsGuard reports whether path is itself a folder macOS asks about, so opening it could wait where
// opening the folder it's in didn't. The path must have no links.
func (a *Access) IsGuard(path string) bool {
	if !a.IsMac {
		return false
	}
	found, ok := guardNamed(a.Home, path)
	return ok && strings.EqualFold(found.folder, path)
}

// Enter refuses a folder that can't be opened.
func (a *Access) Enter(ctx context.Context, folder string) *protocol.Error {
	_, refusal := Read(ctx, a, folder, func() (struct{}, error) {
		opened, err := os.Open(folder) //nolint:gosec // G304: a client can name any folder its user can open.
		if err != nil {
			return struct{}{}, err //nolint:wrapcheck // Refusal reads it.
		}
		return struct{}{}, opened.Close() //nolint:wrapcheck // The same.
	})
	return refusal
}

// IsGuarded reports whether opening path could wait for someone to answer macOS.
func (a *Access) IsGuarded(path string) bool {
	if !a.IsMac {
		return false
	}
	_, found := guardOf(a.Home, path)
	return found
}
