package textsearch

import (
	"runtime"
	"strings"

	"github.com/tjdraper/transom/Runner/internal/gitpatterns"
)

// selection is the files that the patterns to include and leave out let through.
type selection struct {
	include []gitpatterns.Pattern
	exclude []gitpatterns.Pattern
}

func selectionOf(include, exclude []string) selection {
	return selection{include: patternsOf(include), exclude: patternsOf(exclude)}
}

func patternsOf(texts []string) []gitpatterns.Pattern {
	var patterns []gitpatterns.Pattern
	for _, text := range texts {
		if strings.Trim(strings.TrimPrefix(text, "!"), "/") != "" {
			patterns = append(patterns, gitpatterns.Parse(text, runtime.GOOS == "darwin"))
		}
	}
	return patterns
}

// start is whether a file that no pattern to include matches is still in.
func (s selection) start() bool {
	for _, pattern := range s.include {
		if !pattern.Negated {
			return false
		}
	}
	return true
}

// leavesOut reports whether a path, relative to the project, is one to leave out. Nothing in a folder
// that's left out can come back.
func (s selection) leavesOut(path string, isFolder bool) bool {
	isOut, _ := lastOf(s.exclude, path, isFolder)
	return isOut
}

// takesIn reports whether a path is one to include, given whether the folder it's in is.
func (s selection) takesIn(path string, isFolder, isFolderIn bool) bool {
	if isIn, isMatch := lastOf(s.include, path, isFolder); isMatch {
		return isIn
	}
	return isFolderIn
}

// lastOf goes by the last pattern that matches, as Git does.
func lastOf(patterns []gitpatterns.Pattern, path string, isFolder bool) (isIn, isMatch bool) {
	for i := len(patterns) - 1; i >= 0; i-- {
		if patterns[i].Matches(path, isFolder) {
			return !patterns[i].Negated, true
		}
	}
	return false, false
}

// takesFile goes through the folders a file is in.
func (s selection) takesFile(path string) bool {
	isIn := s.start()
	for i := range len(path) {
		if path[i] == '/' {
			if s.leavesOut(path[:i], true) {
				return false
			}
			isIn = s.takesIn(path[:i], true, isIn)
		}
	}
	return !s.leavesOut(path, false) && s.takesIn(path, false, isIn)
}
