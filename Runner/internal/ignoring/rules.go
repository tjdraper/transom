// Package ignoring says what Git ignores, from the .gitignore files at every level.
package ignoring

import (
	"bytes"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"strings"

	"github.com/tjdraper/transom/Runner/internal/gitpatterns"
	"github.com/tjdraper/transom/Runner/internal/repositories"
)

// Finder finds the rules for a folder.
type Finder struct {
	User *repositories.User
	// Projects gives the folders of the projects. One with no repository still goes by its own
	// .gitignore files.
	Projects func() []string
}

// Rules are what's ignored in one folder. They're read once, and don't change.
type Rules struct {
	finder  *Finder
	folder  string
	inside  bool
	all     bool
	fold    bool
	sources []source
}

// source is one file of patterns. Those of a later one win.
type source struct {
	folder   string
	patterns []gitpatterns.Pattern
}

// For reads the rules for what's in folder.
func (f *Finder) For(folder string) *Rules {
	folder = filepath.Clean(folder)
	projects := map[string]bool{}
	for _, project := range f.Projects() {
		projects[project] = true
	}
	rules := &Rules{finder: f, folder: "/"}
	rules.read(projects["/"])
	if folder == "/" {
		return rules
	}
	for name := range strings.SplitSeq(folder[1:], "/") {
		rules = rules.below(name, projects)
	}
	return rules
}

// Below reads the rules for a folder in this one.
func (r *Rules) Below(name string) *Rules {
	return r.below(name, nil)
}

func (r *Rules) below(name string, projects map[string]bool) *Rules {
	folder := filepath.Join(r.folder, name)
	below := &Rules{
		finder: r.finder, folder: folder, inside: r.inside, fold: r.fold,
		all: r.Ignores(name, true), sources: r.sources[:len(r.sources):len(r.sources)],
	}
	if projects[folder] && below.all {
		// Someone opened it, so what the folders above say of it no longer matters.
		below.inside, below.all, below.sources = false, false, nil
	}
	if !below.all {
		below.read(projects[folder])
	}
	return below
}

func (r *Rules) read(isProject bool) {
	if repository, found := repositories.At(r.folder); found {
		settings := r.finder.User.Of(repository)
		r.inside = true
		r.fold = settings.IsTrue("core", "ignorecase")
		// The rules outside a repository don't reach into it.
		r.sources = nil
		if text, err := r.finder.User.Read(r.finder.User.File(settings, "excludesFile", "ignore")); err == nil {
			r.add(text)
		}
		if text, err := repositories.ReadSmall(filepath.Join(repository.Common, "info/exclude")); err == nil {
			r.add(text)
		}
	} else if isProject && !r.inside {
		r.inside = true
		r.fold = runtime.GOOS == "darwin"
	}
	if !r.inside {
		return
	}
	if text, err := repositories.ReadSmallUnlinked(filepath.Join(r.folder, ".gitignore")); err == nil {
		r.add(text)
	}
}

func (r *Rules) add(text []byte) {
	if patterns := parse(text, r.fold); len(patterns) > 0 {
		r.sources = append(r.sources, source{folder: r.folder, patterns: patterns})
	}
}

func parse(text []byte, fold bool) []gitpatterns.Pattern {
	var patterns []gitpatterns.Pattern
	for line := range bytes.Lines(bytes.TrimPrefix(text, []byte("\xEF\xBB\xBF"))) {
		pattern := withoutTrailingSpaces(strings.TrimSuffix(strings.TrimSuffix(string(line), "\n"), "\r"))
		if strings.HasPrefix(pattern, "#") || strings.Trim(strings.TrimPrefix(pattern, "!"), "/") == "" {
			continue
		}
		patterns = append(patterns, gitpatterns.Parse(pattern, fold))
	}
	return patterns
}

// withoutTrailingSpaces keeps a space that has a backslash before it.
func withoutTrailingSpaces(pattern string) string {
	kept := 0
	for i := 0; i < len(pattern); i++ {
		if pattern[i] == '\\' {
			i++
		} else if pattern[i] == ' ' {
			continue
		}
		kept = min(i+1, len(pattern))
	}
	return pattern[:kept]
}

// Ignores reports whether something in the folder is ignored. Git's own folder counts as ignored.
func (r *Rules) Ignores(name string, isFolder bool) bool {
	if r.all {
		return true
	}
	if !r.inside {
		return false
	}
	if name == ".git" {
		return true
	}
	path := filepath.Join(r.folder, name)
	for i := len(r.sources) - 1; i >= 0; i-- {
		from := r.sources[i]
		relative := strings.TrimPrefix(path[len(from.folder):], "/")
		for j := len(from.patterns) - 1; j >= 0; j-- {
			if from.patterns[j].Matches(relative, isFolder) {
				return !from.patterns[j].Negated
			}
		}
	}
	return false
}

// IgnoresEverything reports whether the folder is itself ignored.
func (r *Rules) IgnoresEverything() bool {
	return r.all
}

// Stamp changes when a folder gets different rules of its own, such as an edited .gitignore or a new
// repository.
func Stamp(folder string) string {
	var stamp strings.Builder
	for _, name := range []string{".gitignore", ".git"} {
		info, err := os.Lstat(filepath.Join(folder, name))
		if err != nil {
			stamp.WriteString("-,")
			continue
		}
		stamp.WriteString(info.Mode().Type().String())
		// Git changes its own folder all the time, and only its being there matters.
		if name == ".gitignore" {
			fmt.Fprint(&stamp, info.ModTime().UnixNano(), info.Size())
		}
		stamp.WriteByte(',')
	}
	return stamp.String()
}
