// Package walking goes through a project's folders for a search. It never follows a link to a folder,
// and never enters Git's own.
package walking

import (
	"context"
	"io/fs"
	"os"
	"path/filepath"
	"unicode/utf8"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/files"
	"github.com/tjdraper/transom/Runner/internal/ignoring"
)

// Folder is what's directly in one.
type Folder struct {
	Files   []Item
	Folders []Item
}

// Item is a file or a folder in another.
type Item struct {
	Name      string
	IsIgnored bool
	// IsLink is only for files. What it leads to hasn't been looked at.
	IsLink bool
}

// Read lists a folder, given the rules for what's in it. What has a name that isn't text is left out,
// since no client could open it, and so is what's still being written.
func Read(ctx context.Context, reached *access.Access, path string, rules *ignoring.Rules) (Folder, error) {
	entries, err := Entries(ctx, reached, path)
	if err != nil {
		return Folder{}, err
	}
	var found Folder
	for _, entry := range entries {
		item := Item{Name: entry.Name(), IsLink: entry.Type()&fs.ModeSymlink != 0}
		if item.Name == ".git" || files.IsPartial(item.Name) || !utf8.ValidString(item.Name) {
			continue
		}
		item.IsIgnored = rules.Ignores(item.Name, entry.IsDir())
		switch {
		case entry.IsDir():
			found.Folders = append(found.Folders, item)
		case item.IsLink || entry.Type().IsRegular():
			found.Files = append(found.Files, item)
		}
	}
	return found, nil
}

// Entries is everything in a folder, which macOS may be guarding.
func Entries(ctx context.Context, reached *access.Access, path string) ([]fs.DirEntry, error) {
	if !reached.IsGuard(path) {
		return os.ReadDir(path) //nolint:wrapcheck // The caller only leaves the folder out.
	}
	entries, refusal := access.Read(ctx, reached, path, func() ([]fs.DirEntry, error) { return os.ReadDir(path) })
	if refusal != nil {
		return nil, refusal
	}
	return entries, nil
}

// RulesBelow are the rules for a folder in one that has rules.
func RulesBelow(rules *ignoring.Rules, name string) *ignoring.Rules {
	if rules.IgnoresEverything() {
		// Nothing below can differ, and a package folder has thousands.
		return rules
	}
	return rules.Below(name)
}

// IsFile reports whether a link leads to a file.
func (i Item) IsFile(folder string) bool {
	if !i.IsLink {
		return true
	}
	info, err := os.Stat(filepath.Join(folder, i.Name))
	return err == nil && info.Mode().IsRegular()
}
