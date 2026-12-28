package repositories

import (
	"bytes"
	"encoding/hex"
	"errors"
	"os"
	"path"
	"path/filepath"
	"strings"
)

// ErrNoCommit is returned for a repository with no commit yet, or whose branch has none.
var ErrNoCommit = errors.New("there's no commit")

// errUnreadable is for a repository in a form this build can't read.
var errUnreadable = errors.New("the repository can't be read")

// linksAtMost is how many references can lead to one another, as in Git.
const linksAtMost = 5

// reference is what a name leads to: another name, or a commit.
type reference struct {
	name   string
	commit string
}

// Head is the last commit, as hexadecimal.
func (r Repository) Head(settings Settings) (string, error) {
	look := r.inFiles
	if storage := settings.Value("extensions", "refStorage"); storage != "" && !strings.EqualFold(storage, "files") {
		if !strings.EqualFold(storage, "reftable") {
			return "", errUnreadable
		}
		look = r.inTables
	}
	name := "HEAD"
	for range linksAtMost {
		found, isThere, err := look(name)
		switch {
		case err != nil:
			return "", err
		case !isThere:
			return "", ErrNoCommit
		case found.commit != "":
			return found.commit, nil
		}
		name = found.name
		// Anything else could name a file outside the repository.
		if !strings.HasPrefix(name, "refs/") || path.Clean(name) != name {
			return "", errUnreadable
		}
	}
	return "", errUnreadable
}

// HeadFolders are the folders whose entries change whenever the last commit does.
func (r Repository) HeadFolders() []string {
	folders := []string{r.Own}
	if r.Common != r.Own {
		folders = append(folders, r.Common)
	}
	for _, base := range folders[:len(folders):len(folders)] {
		if tables := filepath.Join(base, "reftable"); isFolder(tables) {
			folders = append(folders, tables)
		}
	}
	head, err := ReadSmall(filepath.Join(r.Own, "HEAD"))
	if err != nil {
		return folders
	}
	name, found := strings.CutPrefix(strings.TrimSpace(string(head)), "ref: ")
	if !found || !strings.HasPrefix(name, "refs/") || path.Clean(name) != name {
		return folders
	}
	// A branch's file is missing while it's packed, and so may be the folders above it.
	folder := r.Common
	for part := range strings.SplitSeq(path.Dir(name), "/") {
		folder = filepath.Join(folder, part)
		if !isFolder(folder) {
			break
		}
		folders = append(folders, folder)
	}
	return folders
}

func isFolder(path string) bool {
	info, err := os.Stat(path)
	return err == nil && info.IsDir()
}

// inFiles looks in the files of their own that references have, then in packed-refs.
func (r Repository) inFiles(name string) (reference, bool, error) {
	folders := []string{r.Own}
	if r.Common != r.Own && name != "HEAD" {
		folders = append(folders, r.Common)
	}
	for _, folder := range folders {
		text, err := ReadSmall(filepath.Join(folder, name))
		if err == nil {
			return parseReference(strings.TrimSpace(string(text)))
		}
	}
	packed, err := readUpTo(filepath.Join(r.Common, "packed-refs"), 0, largestTable)
	if errors.Is(err, os.ErrNotExist) {
		return reference{}, false, nil
	}
	if err != nil {
		return reference{}, false, err
	}
	for line := range bytes.Lines(packed) {
		commit, packedName, _ := strings.Cut(strings.TrimSpace(string(line)), " ")
		if packedName == name {
			return parseReference(commit)
		}
	}
	return reference{}, false, nil
}

func parseReference(text string) (reference, bool, error) {
	if name, found := strings.CutPrefix(text, "ref:"); found {
		return reference{name: strings.TrimSpace(name)}, true, nil
	}
	if _, err := hex.DecodeString(text); err != nil || (len(text) != 40 && len(text) != 64) {
		return reference{}, false, errUnreadable
	}
	return reference{commit: text}, true, nil
}
