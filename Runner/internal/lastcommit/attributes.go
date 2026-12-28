package lastcommit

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

// attributes are what the .gitattributes files say of one file.
type attributes struct {
	values map[string]string
	macros map[string][]string
}

// attributesOf reads them for the file at path in a repository, given relative to its top, by its
// own .gitattributes files and the user's.
func (r *Reader) attributesOf(repository repositories.Repository, settings repositories.Settings, path string) attributes {
	found := attributes{values: map[string]string{}, macros: map[string][]string{"binary": {"-diff", "-merge", "-text"}}}
	fold := settings.IsTrue("core", "ignorecase")
	if text, err := r.User.Read(r.User.File(settings, "attributesFile", "attributes")); err == nil {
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
func (a attributes) read(text []byte, path string, fold, canDefine bool) {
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

func (a attributes) apply(state string, depth int) {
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

func (a attributes) hasFilter() bool {
	filter := a.values["filter"]
	return filter != unspecified && filter != set && filter != unset
}
