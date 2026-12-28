// Package watching hears from the system when folders change. Nothing in it polls, and nothing is
// open or running while nobody is watching.
package watching

import (
	"errors"
	"fmt"
	"strings"
)

// LimitError is returned when the system won't watch any more folders.
type LimitError struct {
	// Setting is the name of the system's setting to raise.
	Setting string
}

func (e *LimitError) Error() string {
	return fmt.Sprintf("the system's limit on watching folders is reached: %s", e.Setting)
}

var errGone = errors.New("the folder is gone")

// FolderEvent is what happened to one folder.
type FolderEvent int

const (
	// EntriesChanged is something made, deleted, or renamed in it.
	EntriesChanged FolderEvent = iota
	// Gone is the folder itself deleted or moved. Nothing more is heard of it.
	Gone
)

// TreeEvent is what happened somewhere in a project.
type TreeEvent int

const (
	// InFolder is a change to something directly in the folder, or to the text of a file there.
	InFolder TreeEvent = iota
	// Below is changes anywhere in the folder, when there were too many to say where.
	Below
	// RulesChanged is that other things may be ignored in the folder and below it now, or that it may
	// have become a repository.
	RulesChanged
	// RootGone is the project's own folder deleted or moved. Nothing more is heard of it.
	RootGone
	// GaveUp is that the system won't watch so many folders. Nothing more is heard.
	GaveUp
)

// TreeChange is one of those, and where.
type TreeChange struct {
	Event  TreeEvent
	Folder string
	// Limit is only for GaveUp.
	Limit *LimitError
}

// IsWithin reports whether path is folder, or somewhere below it.
func IsWithin(folder, path string) bool {
	return path == folder || strings.HasPrefix(path, strings.TrimSuffix(folder, "/")+"/")
}

// IsLimit reports whether err is the system's own limit.
func IsLimit(err error) bool {
	var limit *LimitError
	return errors.As(err, &limit)
}
