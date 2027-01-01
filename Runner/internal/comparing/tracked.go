package comparing

import (
	"errors"
	"maps"
	"strings"

	"github.com/go-git/go-git/v6/plumbing"
	"github.com/go-git/go-git/v6/plumbing/filemode"

	"github.com/tjdraper/transom/Runner/internal/lastcommit"
)

// tracked is what Git has directly in one folder, in its index or in the last commit.
type tracked struct {
	files   map[string]trackedFile
	folders map[string]*tracked
}

// trackedFile is comparable, which tells whether Git has something else of a file now.
type trackedFile struct {
	// id is the hash of its bytes, or of a submodule's commit.
	id   plumbing.Hash
	mode uint32
	// size, seconds, and nanoseconds are of the file itself, when Git last looked at it.
	size, seconds, nanoseconds uint32
	// isInIndex is false for one that's only in the last commit.
	isInIndex  bool
	isUnmerged bool
	// isLeftAlone is for one that Git was told to take for unchanged, and isLeftOut for one that a sparse
	// checkout leaves out.
	isLeftAlone, isLeftOut bool
	// staged is how the index differs from the last commit.
	staged Mark
}

func (f trackedFile) isCommitted() bool {
	return f.staged != New
}

func (f trackedFile) isSubmodule() bool {
	return f.mode == uint32(filemode.Submodule)
}

func (t *tracked) put(name string, file trackedFile) {
	if t.files == nil {
		t.files = map[string]trackedFile{}
	}
	t.files[name] = file
}

// make gives the folder at a path in this one, and adds it when it isn't there.
func (t *tracked) make(path string) *tracked {
	if path == "" {
		return t
	}
	folder := t
	for name := range strings.SplitSeq(path, "/") {
		next := folder.folders[name]
		if next == nil {
			next = &tracked{}
			if folder.folders == nil {
				folder.folders = map[string]*tracked{}
			}
			folder.folders[name] = next
		}
		folder = next
	}
	return folder
}

// at is the folder at a path in this one, or nil.
func (t *tracked) at(path string) *tracked {
	if path == "" {
		return t
	}
	for name := range strings.SplitSeq(path, "/") {
		t = t.below(name)
	}
	return t
}

func (t *tracked) below(name string) *tracked {
	if t == nil {
		return nil
	}
	return t.folders[name]
}

func (t *tracked) file(name string) (trackedFile, bool) {
	if t == nil {
		return trackedFile{}, false
	}
	file, found := t.files[name]
	return file, found
}

// wasCommitted reports whether anything in the folder should be there, as far as the last commit knows.
func (t *tracked) wasCommitted() bool {
	if t == nil {
		return false
	}
	for _, file := range t.files {
		if file.isMissed() {
			return true
		}
	}
	for _, folder := range t.folders {
		if folder.wasCommitted() {
			return true
		}
	}
	return false
}

// isMissed reports whether the file not being there is a change.
func (f trackedFile) isMissed() bool {
	return f.isCommitted() && !f.isLeftOut && !f.isLeftAlone
}

// isSame reports whether Git has the same of both folders, apart from what's in the folders in them.
func (t *tracked) isSame(other *tracked) bool {
	if t == nil || other == nil {
		return t == other
	}
	return maps.Equal(t.files, other.files)
}

// committedAtMost is more than the files and folders of any project. A few small objects can name
// one another so that they come to billions.
const committedAtMost = 5_000_000

var errTooMany = errors.New("the last commit has too many files")

// committed marks how the index differs from a commit, and adds what only the commit has.
type committed struct {
	objects *lastcommit.Objects
	count   int
}

// compare goes through a folder of both. known is what the index says of it, if anything.
func (c *committed) compare(in *tracked, known *knownFolder, id plumbing.Hash) error {
	if known != nil && known.isValid && known.id == id {
		return nil
	}
	entries, err := c.objects.Folder(id)
	if err != nil {
		return err //nolint:wrapcheck // Only whether it failed matters.
	}
	if c.count += len(entries); c.count > committedAtMost {
		return errTooMany
	}
	files, folders := map[string]bool{}, map[string]bool{}
	for _, entry := range entries {
		if !isName(entry.Name) {
			continue
		}
		staged, isStaged := in.files[entry.Name]
		if entry.Mode == filemode.Dir {
			if isStaged && staged.mode == uint32(filemode.Dir) && staged.id == entry.Hash {
				// A sparse checkout leaves all of it out.
				files[entry.Name] = true
				continue
			}
			folders[entry.Name] = true
			var below *knownFolder
			if known != nil {
				below = known.folders[entry.Name]
			}
			if err := c.compare(in.make(entry.Name), below, entry.Hash); err != nil {
				return err
			}
			continue
		}
		files[entry.Name] = true
		// Git once let a group write to a file, and still reads that as an ordinary one.
		mode := uint32(entry.Mode)
		if entry.Mode == filemode.Deprecated {
			mode = uint32(filemode.Regular)
		}
		switch {
		case !isStaged:
			in.put(entry.Name, trackedFile{id: entry.Hash, mode: mode})
		case staged.id != entry.Hash || staged.mode != mode || staged.isUnmerged:
			staged.staged = Changed
			in.files[entry.Name] = staged
		}
	}
	for name, file := range in.files {
		if !files[name] {
			file.staged = New
			in.files[name] = file
		}
	}
	for name, folder := range in.folders {
		if !folders[name] {
			folder.markNew()
		}
	}
	return nil
}

func (t *tracked) markNew() {
	for name, file := range t.files {
		file.staged = New
		t.files[name] = file
	}
	for _, folder := range t.folders {
		folder.markNew()
	}
}
