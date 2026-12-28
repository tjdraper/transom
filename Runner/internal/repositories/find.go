// Package repositories finds Git repositories, and reads how they're set up, without ever running
// Git or anything a repository names.
package repositories

import (
	"os"
	"path/filepath"
	"strings"
)

// Repository is where a repository keeps its files.
type Repository struct {
	// Top is the folder its files are in.
	Top string
	// Own is its .git folder. For a worktree or a submodule, that's elsewhere.
	Own string
	// Common has what a worktree shares with the others, and is the same as Own without them.
	Common string
}

// At finds the repository whose top folder is folder.
func At(folder string) (Repository, bool) {
	dotGit := filepath.Join(folder, ".git")
	info, err := os.Stat(dotGit)
	if err != nil {
		return Repository{}, false
	}
	own := dotGit
	if !info.IsDir() {
		text, err := ReadSmall(dotGit)
		if err != nil {
			return Repository{}, false
		}
		path, found := strings.CutPrefix(strings.TrimSpace(string(text)), "gitdir: ")
		if !found {
			return Repository{}, false
		}
		own = from(folder, path)
	}
	if _, err := os.Lstat(filepath.Join(own, "HEAD")); err != nil {
		return Repository{}, false
	}
	found := Repository{Top: folder, Own: own, Common: own}
	if text, err := ReadSmall(filepath.Join(own, "commondir")); err == nil {
		found.Common = from(own, strings.TrimSpace(string(text)))
	}
	return found, true
}

// Holding finds the repository that the folder at path is in.
func Holding(folder string) (Repository, bool) {
	for {
		if found, ok := At(folder); ok {
			return found, true
		}
		above := filepath.Dir(folder)
		if above == folder {
			return Repository{}, false
		}
		folder = above
	}
}

func from(folder, path string) string {
	if filepath.IsAbs(path) {
		return filepath.Clean(path)
	}
	return filepath.Join(folder, path)
}
