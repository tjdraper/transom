// Package folders lists the folders on the runner's computer.
package folders

import (
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"unicode/utf8"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/files"
	"github.com/tjdraper/transom/Runner/internal/ignoring"
	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// Lister lists folders.
type Lister struct {
	access *access.Access
	rules  *ignoring.Finder
	read   func(path string) ([]fs.DirEntry, error)
}

// NewLister makes a lister that marks what the rules ignore.
func NewLister(reached *access.Access, rules *ignoring.Finder) *Lister {
	return &Lister{access: reached, rules: rules, read: os.ReadDir}
}

// List is what's in the folder at path, by name.
func (l *Lister) List(ctx context.Context, path string) ([]protocol.Entry, *protocol.Error) {
	return access.Read(ctx, l.access, path, func() ([]protocol.Entry, error) {
		found, err := l.read(path)
		if err != nil {
			return nil, err
		}
		return entriesOf(path, found, l.rules.For(path)), nil
	})
}

func entriesOf(folder string, found []fs.DirEntry, rules *ignoring.Rules) []protocol.Entry {
	entries := make([]protocol.Entry, 0, len(found))
	for _, item := range found {
		if files.IsPartial(item.Name()) {
			continue
		}
		entry := protocol.Entry{Name: item.Name(), Kind: kindOf(item.Type())}
		if item.Type()&fs.ModeSymlink != 0 {
			entry.Link = true
			entry.Kind = kindOfLink(folder, item.Name())
		}
		// Git takes a link to a folder for a file.
		entry.Ignored = rules.Ignores(item.Name(), item.IsDir())
		if !utf8.ValidString(entry.Name) {
			entry.Name = strings.ToValidUTF8(entry.Name, "\uFFFD")
			entry.Unusable = true
		}
		entries = append(entries, entry)
	}
	return entries
}

func kindOf(mode fs.FileMode) string {
	switch {
	case mode.IsRegular():
		return "file"
	case mode.IsDir():
		return "folder"
	default:
		return "other"
	}
}

func kindOfLink(folder, name string) string {
	target, err := filepath.EvalSymlinks(filepath.Join(folder, name))
	if err != nil {
		return "other"
	}
	info, err := os.Stat(target)
	if err != nil {
		return "other"
	}
	// A tree that followed a link back to a folder it's in would never end.
	if inside, err := filepath.EvalSymlinks(folder); err != nil || (info.IsDir() && holds(target, inside)) {
		return "other"
	}
	return kindOf(info.Mode())
}

func holds(folder, path string) bool {
	relative, err := filepath.Rel(folder, path)
	return err == nil && relative != ".." && !strings.HasPrefix(relative, "../")
}

// revisionOf is the same for the same entries, so a client that comes back learns whether a folder
// changed without the runner having kept anything.
func revisionOf(entries []protocol.Entry) string {
	hash := sha256.New()
	// Entries always encode, and a hash takes everything written to it.
	_ = json.NewEncoder(hash).Encode(entries)
	return "r_" + base64.RawURLEncoding.EncodeToString(hash.Sum(nil)[:12])
}
