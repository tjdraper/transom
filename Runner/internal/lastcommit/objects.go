package lastcommit

import (
	"errors"
	"io"
	"strings"

	"github.com/go-git/go-billy/v6/osfs"
	"github.com/go-git/go-git/v6/plumbing"
	"github.com/go-git/go-git/v6/plumbing/cache"
	"github.com/go-git/go-git/v6/plumbing/format/config"
	"github.com/go-git/go-git/v6/plumbing/object"
	"github.com/go-git/go-git/v6/storage/filesystem"

	"github.com/tjdraper/transom/Runner/internal/repositories"
)

// largestOther is more than a commit, or a list of one folder's files, ever needs.
const largestOther = 64 << 20

var (
	errTooLarge = errors.New("it's too large to read")
	errFormat   = errors.New("the repository is in a form this build can't read")
)

// Objects are what a repository has committed. Its own files are read, and nothing is ever fetched,
// even for a partial clone.
type Objects struct {
	// Format is the kind of hash the repository uses.
	Format  config.ObjectFormat
	storage *filesystem.Storage
}

// FormatOf is the kind of hash a repository uses.
func FormatOf(settings repositories.Settings) (config.ObjectFormat, error) {
	switch strings.ToLower(settings.Value("extensions", "objectFormat")) {
	case "", "sha1":
		return config.SHA1, nil
	case "sha256":
		return config.SHA256, nil
	default:
		return "", errFormat
	}
}

// OpenObjects opens them for reading, until Close.
func OpenObjects(repository repositories.Repository, settings repositories.Settings) (*Objects, error) {
	format, err := FormatOf(settings)
	if err != nil {
		return nil, err
	}
	return &Objects{Format: format, storage: filesystem.NewStorageWithOptions(
		osfs.New(repository.Common), cache.NewObjectLRU(16*cache.MiByte),
		filesystem.Options{AlternatesFS: osfs.New("/"), ObjectFormat: format},
	)}, nil
}

// Close lets go of the files they're in.
func (o *Objects) Close() {
	_ = o.storage.Close()
}

// TopOf is the top folder of a commit, which Folder reads.
func (o *Objects) TopOf(commit string) (plumbing.Hash, error) {
	id, ok := plumbing.FromHex(commit)
	if !ok {
		return id, errFormat
	}
	if o.isTooLarge(id) {
		return id, errTooLarge
	}
	found, err := object.GetCommit(o.storage, id)
	if err != nil {
		return id, err //nolint:wrapcheck // Only whether it failed matters.
	}
	return found.TreeHash, nil
}

// Folder is what's committed directly in one.
func (o *Objects) Folder(id plumbing.Hash) ([]object.TreeEntry, error) {
	if o.isTooLarge(id) {
		return nil, errTooLarge
	}
	found, err := object.GetTree(o.storage, id)
	if err != nil {
		return nil, err //nolint:wrapcheck // The same.
	}
	return found.Entries, nil
}

func (o *Objects) isTooLarge(id plumbing.Hash) bool {
	size, err := o.storage.EncodedObjectSize(id)
	return err == nil && size > largestOther
}

// File is a committed file's bytes, unless there are more than atMost.
func (o *Objects) File(id plumbing.Hash, atMost int64) (data []byte, err error) {
	size, err := o.storage.EncodedObjectSize(id)
	if err != nil {
		return nil, err //nolint:wrapcheck // The same.
	}
	if size > atMost {
		return nil, errTooLarge
	}
	found, err := o.storage.EncodedObject(plumbing.BlobObject, id)
	if err != nil {
		return nil, err //nolint:wrapcheck // The same.
	}
	reader, err := found.Reader()
	if err != nil {
		return nil, err //nolint:wrapcheck // The same.
	}
	defer func() { _ = reader.Close() }()
	data, err = io.ReadAll(io.LimitReader(reader, atMost+1))
	if err == nil && int64(len(data)) > atMost {
		return nil, errTooLarge
	}
	return data, err //nolint:wrapcheck // The same.
}
