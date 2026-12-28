package repositories

import (
	"context"
	"io/fs"
	"os"
	"path/filepath"
	"sync"
	"time"

	"github.com/tjdraper/transom/Runner/internal/access"
)

// guardedTakes is how long to wait for one of the user's files that macOS guards. Listing a folder
// can't wait for someone to answer macOS about a file they never asked for.
const guardedTakes = 250 * time.Millisecond

// User is one user's own settings for Git.
type User struct {
	home   string
	system string
	access *access.Access

	mu sync.Mutex
	// guarded are the user's files that macOS guards, such as ones linked to iCloud Drive.
	guarded map[string]*guardedFile
}

type guardedFile struct {
	seen fs.FileInfo
	// read is closed once text and err are set.
	read chan struct{}
	text []byte
	err  error
}

// NewUser reads the settings of the user that access is for.
func NewUser(reached *access.Access) *User {
	return &User{home: reached.Home, system: "/etc/gitconfig", access: reached, guarded: map[string]*guardedFile{}}
}

func (u *User) settings() Settings {
	return Settings{}.
		with(u.system, u.home, u.Read).
		with(filepath.Join(u.home, ".config/git/config"), u.home, u.Read).
		with(filepath.Join(u.home, ".gitconfig"), u.home, u.Read)
}

// File finds the file of the user's own that a setting names, or the one Git uses without it.
func (u *User) File(settings Settings, key, usual string) string {
	if path := settings.Value("core", key); path != "" {
		return expand(path, u.home, u.home)
	}
	return filepath.Join(u.home, ".config/git", usual)
}

// Read reads one of the user's own files.
func (u *User) Read(path string) ([]byte, error) {
	if !u.access.IsGuarded(path) {
		return ReadSmall(path)
	}
	info, err := os.Stat(path)
	if err != nil {
		return nil, err //nolint:wrapcheck // Only whether there is one matters.
	}
	u.mu.Lock()
	file := u.guarded[path]
	if file == nil || !isSame(file.seen, info) {
		file = &guardedFile{seen: info, read: make(chan struct{})}
		u.guarded[path] = file
		go func() {
			defer close(file.read)
			file.text, file.err = ReadSmall(path)
		}()
	}
	u.mu.Unlock()

	timer := time.NewTimer(guardedTakes)
	defer timer.Stop()
	select {
	case <-file.read:
		if file.err != nil {
			// It might be allowed the next time.
			u.mu.Lock()
			defer u.mu.Unlock()
			if u.guarded[path] == file {
				delete(u.guarded, path)
			}
		}
		return file.text, file.err
	case <-timer.C:
		return nil, context.DeadlineExceeded
	}
}

func isSame(one, other fs.FileInfo) bool {
	return os.SameFile(one, other) && one.Size() == other.Size() && one.ModTime().Equal(other.ModTime())
}
