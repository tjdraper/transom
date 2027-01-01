package repositories

import (
	"bytes"
	"path/filepath"
	"strings"

	"github.com/go-git/go-git/v6/plumbing/format/config"
)

// includesAtMost is how deep one settings file can include another, as in Git.
const includesAtMost = 10

// Settings are Git's, with later files winning. Only the keys the runner asks for are ever read, and
// none of them is a command.
type Settings struct {
	files []*config.Config
}

// Of reads a repository's settings on top of the user's.
func (u *User) Of(repository Repository) Settings {
	settings := u.settings()
	settings = settings.with(filepath.Join(repository.Common, "config"), u.home, ReadSmall)
	if settings.IsTrue("extensions", "worktreeConfig") {
		settings = settings.with(filepath.Join(repository.Own, "config.worktree"), u.home, ReadSmall)
	}
	return settings
}

// Value is the last value set, or empty.
func (s Settings) Value(section, key string) string {
	for i := len(s.files) - 1; i >= 0; i-- {
		if s.files[i].HasSection(section) && s.files[i].Section(section).HasOption(key) {
			return s.files[i].Section(section).Option(key)
		}
	}
	return ""
}

// IsTrue reads a value the way Git reads true and false.
func (s Settings) IsTrue(section, key string) bool {
	switch strings.ToLower(s.Value(section, key)) {
	case "true", "yes", "on", "1":
		return true
	default:
		return false
	}
}

// IsFalse is for a setting that's true when it isn't set.
func (s Settings) IsFalse(section, key string) bool {
	switch strings.ToLower(s.Value(section, key)) {
	case "false", "no", "off", "0":
		return true
	default:
		return false
	}
}

type reader func(path string) ([]byte, error)

// with leaves s as it is, since the user's settings are shared.
func (s Settings) with(path, home string, read reader) Settings {
	return Settings{files: append(s.files[:len(s.files):len(s.files)], load(path, home, read, 0)...)}
}

func load(path, home string, read reader, depth int) []*config.Config {
	text, err := read(path)
	if err != nil {
		return nil
	}
	file := config.New()
	// What comes before a mistake still counts.
	_ = config.NewDecoder(bytes.NewReader(text)).Decode(file)
	var files []*config.Config
	if depth < includesAtMost && file.HasSection("include") {
		for _, included := range file.Section("include").OptionAll("path") {
			files = append(files, load(expand(included, filepath.Dir(path), home), home, read, depth+1)...)
		}
	}
	return append(files, file)
}

func expand(path, folder, home string) string {
	if rest, found := strings.CutPrefix(path, "~/"); found {
		return filepath.Join(home, rest)
	}
	return from(folder, path)
}
