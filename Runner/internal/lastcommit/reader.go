// Package lastcommit reads a file as the last commit has it, for the gutter. It never runs Git, since
// a repository's own settings can name commands for Git to run, and it works in projects nobody has
// trusted.
package lastcommit

import (
	"bytes"
	"context"
	"errors"
	"path/filepath"
	"strings"

	"github.com/go-git/go-git/v6/plumbing/filemode"
	"github.com/go-git/go-git/v6/plumbing/object"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/conversions"
	"github.com/tjdraper/transom/Runner/internal/ignoring"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/repositories"
	"github.com/tjdraper/transom/Runner/internal/textencoding"
)

// largestText is what the gutter has marks for.
const largestText = 2 << 20

// The states of §13 of the spec.
const (
	committed    = "committed"
	isNew        = "new"
	ignored      = "ignored"
	noRepository = "noRepository"
	filtered     = "filtered"
	tooLarge     = "tooLarge"
	unavailable  = "unavailable"
)

// Reader reads the last commit of any repository.
type Reader struct {
	Access *access.Access
	User   *repositories.User
	Rules  *ignoring.Finder
}

// Find finds the repository that the file at path is in.
func (r *Reader) Find(ctx context.Context, path string) (repository repositories.Repository, found bool, refusal *protocol.Error) {
	if !filepath.IsAbs(path) || strings.ContainsRune(path, 0) {
		return repository, false, protocol.InvalidParams()
	}
	holding, refusal := access.Read(ctx, r.Access, path, func() (*repositories.Repository, error) {
		if holding, ok := repositories.Holding(filepath.Dir(resolved(path))); ok {
			return &holding, nil
		}
		return nil, nil // Not being in one isn't an error.
	})
	if holding == nil {
		return repository, false, refusal
	}
	return *holding, true, nil
}

// Read answers git/committed for the file at path in a repository that Find found.
func (r *Reader) Read(ctx context.Context, repository repositories.Repository, path string) (protocol.CommittedText, *protocol.Error) {
	return access.Read(ctx, r.Access, path, func() (protocol.CommittedText, error) {
		return r.read(repository, resolved(path)), nil
	})
}

func (r *Reader) read(repository repositories.Repository, path string) protocol.CommittedText {
	if !strings.HasPrefix(path, strings.TrimSuffix(repository.Top, "/")+"/") {
		return protocol.CommittedText{State: noRepository}
	}
	settings := r.User.Of(repository)
	relative := strings.TrimPrefix(path[len(repository.Top):], "/")
	head, err := repository.Head(settings)
	var data []byte
	var state string
	switch {
	case errors.Is(err, repositories.ErrNoCommit):
		state = isNew
	case err != nil:
		state = unavailable
	default:
		data, state = committedFile(repository, settings, head, relative)
	}
	if state == isNew && r.Rules.For(filepath.Dir(path)).Ignores(filepath.Base(path), false) {
		state = ignored
	}
	if state != committed {
		return protocol.CommittedText{State: state}
	}
	attributes := conversions.Of(r.User, repository, settings, relative)
	if attributes.Filter() != "" || (attributes.HasID() && bytes.Contains(data, []byte("$Id"))) {
		return protocol.CommittedText{State: filtered}
	}
	text, _, isText := textencoding.DecodeBytes(attributes.CheckedOut(data))
	if !isText {
		return protocol.CommittedText{State: filtered}
	}
	return protocol.CommittedText{State: committed, Text: &text}
}

// resolved follows links, for a file that may have been deleted.
func resolved(path string) string {
	if found, err := filepath.EvalSymlinks(path); err == nil {
		return found
	}
	if folder, err := filepath.EvalSymlinks(filepath.Dir(path)); err == nil {
		return filepath.Join(folder, filepath.Base(path))
	}
	return path
}

// committedFile finds a file's own bytes in a commit, or the state that says why there are none.
func committedFile(repository repositories.Repository, settings repositories.Settings, head, path string) (data []byte, state string) {
	objects, err := OpenObjects(repository, settings)
	if err != nil {
		return nil, unavailable
	}
	defer objects.Close()
	next, err := objects.TopOf(head)
	if err != nil {
		return nil, unavailable
	}
	parts := strings.Split(path, "/")
	for i, name := range parts {
		entries, err := objects.Folder(next)
		if err != nil {
			return nil, unavailable
		}
		entry := entryNamed(entries, name)
		isLast := i == len(parts)-1
		switch {
		case entry == nil, isLast == (entry.Mode == filemode.Dir), entry.Mode == filemode.Submodule:
			return nil, isNew
		case !isLast && entry.Mode != filemode.Dir:
			return nil, isNew
		case isLast && entry.Mode == filemode.Symlink:
			// What's committed is where the link led, and not a text.
			return nil, filtered
		}
		next = entry.Hash
	}
	data, err = objects.File(next, largestText)
	switch {
	case errors.Is(err, errTooLarge):
		return nil, tooLarge
	case err != nil:
		return nil, unavailable
	}
	return data, committed
}

func entryNamed(entries []object.TreeEntry, name string) *object.TreeEntry {
	for i := range entries {
		if entries[i].Name == name {
			return &entries[i]
		}
	}
	return nil
}
