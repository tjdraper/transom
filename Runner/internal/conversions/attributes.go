// Package conversions does what Git does to a file's text as it checks the file out or takes it in. It
// never runs a filter that a repository names, and says when there is one.
package conversions

import (
	"bytes"
	"path/filepath"
	"strconv"
	"strings"

	"github.com/tjdraper/transom/Runner/internal/gitpatterns"
	"github.com/tjdraper/transom/Runner/internal/repositories"
)

// The values of an attribute that isn't given one of its own.
const (
	set         = "\x00set"
	unset       = "\x00unset"
	unspecified = ""
)

// Attributes are what the .gitattributes files say of one file.
type Attributes struct {
	values   map[string]string
	macros   map[string][]string
	settings repositories.Settings
}

// Of reads them for the file at path in a repository, given relative to its top, by its own
// .gitattributes files and the user's.
func Of(user *repositories.User, repository repositories.Repository, settings repositories.Settings, path string) Attributes {
	found := Attributes{
		values: map[string]string{}, macros: map[string][]string{"binary": {"-diff", "-merge", "-text"}}, settings: settings,
	}
	fold := settings.IsTrue("core", "ignorecase")
	if text, err := user.Read(user.File(settings, "attributesFile", "attributes")); err == nil {
		found.read(text, path, fold, true)
	}
	folder, rest := repository.Top, path
	for {
		if text, err := repositories.ReadSmallUnlinked(filepath.Join(folder, ".gitattributes")); err == nil {
			found.read(text, rest, fold, folder == repository.Top)
		}
		name, below, isFolder := strings.Cut(rest, "/")
		if !isFolder {
			break
		}
		folder, rest = filepath.Join(folder, name), below
	}
	if text, err := repositories.ReadSmall(filepath.Join(repository.Common, "info/attributes")); err == nil {
		found.read(text, path, fold, true)
	}
	return found
}

// read goes by one file, whose lines win over what was read before. Only some files can define macros.
func (a Attributes) read(text []byte, path string, fold, canDefine bool) {
	for line := range bytes.Lines(bytes.TrimPrefix(text, []byte("\xEF\xBB\xBF"))) {
		pattern, rest := cutPattern(strings.Trim(string(line), " \t\r\n"))
		if name, isMacro := strings.CutPrefix(pattern, "[attr]"); isMacro {
			if canDefine {
				a.macros[name] = strings.Fields(rest)
			}
			continue
		}
		if strings.Trim(pattern, "/") == "" || pattern[0] == '#' || pattern[0] == '!' {
			continue
		}
		if gitpatterns.Parse(pattern, fold).Matches(path, false) {
			for _, state := range strings.Fields(rest) {
				a.apply(state, 0)
			}
		}
	}
}

func cutPattern(line string) (pattern, rest string) {
	if strings.HasPrefix(line, `"`) {
		if quoted, err := strconv.QuotedPrefix(line); err == nil {
			if pattern, err = strconv.Unquote(quoted); err == nil {
				return pattern, line[len(quoted):]
			}
		}
	}
	end := strings.IndexAny(line, " \t")
	if end < 0 {
		return line, ""
	}
	return line[:end], line[end:]
}

func (a Attributes) apply(state string, depth int) {
	name, value := state, set
	switch state[0] {
	case '-':
		name, value = state[1:], unset
	case '!':
		name, value = state[1:], unspecified
	default:
		if before, after, found := strings.Cut(state, "="); found {
			name, value = before, after
		}
	}
	a.values[name] = value
	// A macro can name itself.
	if value == set && depth < 10 {
		for _, state := range a.macros[name] {
			a.apply(state, depth+1)
		}
	}
}

// Filter is the name of the filter that the file goes through, or empty.
func (a Attributes) Filter() string {
	switch filter := a.values["filter"]; filter {
	case set, unset:
		return ""
	default:
		return filter
	}
}

// HasID reports whether Git fills in $Id$ as it checks the file out.
func (a Attributes) HasID() bool {
	return a.values["ident"] == set
}

// HasEncoding reports whether Git has the file in another encoding than it's checked out with.
func (a Attributes) HasEncoding() bool {
	switch a.values["working-tree-encoding"] {
	case unspecified, set, unset:
		return false
	default:
		return true
	}
}
