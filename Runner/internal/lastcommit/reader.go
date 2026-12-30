// Package lastcommit reads a file as the last commit has it, for the gutter. It never runs Git, since
// a repository's own settings can name commands for Git to run, and it works in projects nobody has
// trusted.
package lastcommit

import (
	"bytes"
	"context"
	"errors"
	"io"
	"path/filepath"
	"strings"

	"github.com/go-git/go-billy/v6/osfs"
	"github.com/go-git/go-git/v6/plumbing"
	"github.com/go-git/go-git/v6/plumbing/cache"
	"github.com/go-git/go-git/v6/plumbing/filemode"
	"github.com/go-git/go-git/v6/plumbing/format/config"
	"github.com/go-git/go-git/v6/plumbing/object"
	"github.com/go-git/go-git/v6/storage/filesystem"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/ignoring"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/repositories"
	"github.com/tjdraper/transom/Runner/internal/textencoding"
)

const (
	// largestText is what the gutter has marks for.
	largestText = 2 << 20

	// largestOther is more than a commit, or a list of one folder's files, ever needs.
	largestOther = 64 << 20
)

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

var errTooLarge = errors.New("it's too large to read")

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
	head, err := repository.Head(settings)
	if errors.Is(err, repositories.ErrNoCommit) {
		return protocol.CommittedText{State: noRepository}
	}
	if err != nil {
		return protocol.CommittedText{State: unavailable}
	}
	relative := strings.TrimPrefix(path[len(repository.Top):], "/")
	data, state := committedFile(repository, settings, head, relative)
	if state == isNew && r.Rules.For(filepath.Dir(path)).Ignores(filepath.Base(path), false) {
		state = ignored
	}
	if state != committed {
		return protocol.CommittedText{State: state}
	}
	attributes := r.attributesOf(repository, settings, relative)
	// Git also fills in $Id$ as it checks a file out.
	if attributes.hasFilter() || (attributes.values["ident"] == set && bytes.Contains(data, []byte("$Id"))) {
		return protocol.CommittedText{State: filtered}
	}
	text, _, isText := textencoding.DecodeBytes(withEndings(data, attributes, settings))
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
	format := config.SHA1
	switch strings.ToLower(settings.Value("extensions", "objectFormat")) {
	case "", "sha1":
	case "sha256":
		format = config.SHA256
	default:
		return nil, unavailable
	}
	// Its own files are read here and nothing is ever fetched, even for a partial clone.
	storage := filesystem.NewStorageWithOptions(osfs.New(repository.Common), cache.NewObjectLRU(16*cache.MiByte), filesystem.Options{
		AlternatesFS: osfs.New("/"), ObjectFormat: format,
	})
	defer func() { _ = storage.Close() }()

	id, ok := plumbing.FromHex(head)
	if !ok {
		return nil, unavailable
	}
	if isTooLarge(storage, id) {
		return nil, unavailable
	}
	commit, err := object.GetCommit(storage, id)
	if err != nil {
		return nil, unavailable
	}
	next := commit.TreeHash
	parts := strings.Split(path, "/")
	for i, name := range parts {
		if isTooLarge(storage, next) {
			return nil, unavailable
		}
		tree, err := object.GetTree(storage, next)
		if err != nil {
			return nil, unavailable
		}
		entry := entryNamed(tree, name)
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
	data, err = blob(storage, next)
	switch {
	case errors.Is(err, errTooLarge):
		return nil, tooLarge
	case err != nil:
		return nil, unavailable
	}
	return data, committed
}

func entryNamed(tree *object.Tree, name string) *object.TreeEntry {
	for i := range tree.Entries {
		if tree.Entries[i].Name == name {
			return &tree.Entries[i]
		}
	}
	return nil
}

func isTooLarge(storage *filesystem.Storage, id plumbing.Hash) bool {
	size, err := storage.EncodedObjectSize(id)
	return err == nil && size > largestOther
}

func blob(storage *filesystem.Storage, id plumbing.Hash) (data []byte, err error) {
	size, err := storage.EncodedObjectSize(id)
	if err != nil {
		return nil, err //nolint:wrapcheck // Only whether it failed matters.
	}
	if size > largestText {
		return nil, errTooLarge
	}
	found, err := storage.EncodedObject(plumbing.BlobObject, id)
	if err != nil {
		return nil, err //nolint:wrapcheck // The same.
	}
	reader, err := found.Reader()
	if err != nil {
		return nil, err //nolint:wrapcheck // The same.
	}
	defer func() { _ = reader.Close() }()
	data, err = io.ReadAll(io.LimitReader(reader, largestText+1))
	if err == nil && len(data) > largestText {
		return nil, errTooLarge
	}
	return data, err //nolint:wrapcheck // The same.
}
