package comparing

import (
	"errors"
	"fmt"
	"io/fs"
	"log/slog"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/go-git/go-git/v6/plumbing/format/config"

	"github.com/tjdraper/transom/Runner/internal/lastcommit"
	"github.com/tjdraper/transom/Runner/internal/repositories"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

// repository is one that some of a project's files are in.
type repository struct {
	repositories.Repository

	user *repositories.User
	log  *slog.Logger
	// own tells whether another repository has taken its place.
	own   fs.FileInfo
	watch *lastcommit.Watch

	// These are as of the last load.
	settings repositories.Settings
	format   config.ObjectFormat
	// indexed is when the index was written.
	indexed            time.Time
	hasModes, hasLinks bool
	head               string
	tracked            *tracked
	isReadable         bool
	// state is of the index and the last commit, and setUp of what else decides how files compare.
	state, setUp string
}

func newRepository(found repositories.Repository, user *repositories.User, log *slog.Logger) *repository {
	r := &repository{Repository: found, user: user, log: log}
	r.own, _ = os.Stat(found.Own)
	r.load()
	return r
}

// isStill reports whether the repository at the same folder is this one.
func (r *repository) isStill(found repositories.Repository) bool {
	own, err := os.Stat(found.Own)
	return err == nil && r.own != nil && found == r.Repository && os.SameFile(own, r.own)
}

// listen has hear called whenever the repository may have changed. The caller looks again after the
// first time, since it can have changed since it was loaded.
func (r *repository) listen(watcher *watching.Watcher, hear func()) {
	if r.watch != nil {
		r.watch.Renew()
		return
	}
	r.watch = lastcommit.NewWatch(watcher, r.Repository, r.log, hear)
}

func (r *repository) stopListening() {
	if r.watch != nil {
		r.watch.Stop()
	}
}

// loadAgain loads what may have changed. It reports whether anything did, and whether every file has to
// be compared again for it.
func (r *repository) loadAgain() (hasChanged, isSetUpAnew bool) {
	state, setUp := r.state, r.setUp
	if r.stateNow() == state && r.setUpNow() == setUp {
		return false, false
	}
	r.load()
	return true, r.setUp != setUp
}

func (r *repository) stateNow() string {
	head, err := r.Head(r.user.Of(r.Repository))
	return fmt.Sprint(head, err, stampOf(filepath.Join(r.Own, "index")))
}

func (r *repository) setUpNow() string {
	var stamp strings.Builder
	for _, path := range []string{"config", "info/exclude", "info/attributes"} {
		stamp.WriteString(stampOf(filepath.Join(r.Common, path)))
	}
	stamp.WriteString(stampOf(filepath.Join(r.Own, "config.worktree")))
	return stamp.String()
}

// stampOf changes when a file does.
func stampOf(path string) string {
	info, err := os.Stat(path)
	if err != nil {
		return "-,"
	}
	return fmt.Sprint(info.ModTime().UnixNano(), info.Size()) + ","
}

func (r *repository) load() {
	// These are taken first, so a change meanwhile still looks like one.
	r.state, r.setUp = r.stateNow(), r.setUpNow()
	r.settings = r.user.Of(r.Repository)
	r.hasModes, r.hasLinks = !r.settings.IsFalse("core", "filemode"), !r.settings.IsFalse("core", "symlinks")
	r.tracked, r.isReadable, r.head = nil, false, ""
	tracked, err := r.read()
	if err != nil {
		r.log.Warn("a repository's files can't be compared", "reason", withoutPath(err))
		return
	}
	r.tracked, r.isReadable = tracked, true
}

// withoutPath leaves the path out of a system error, since it ends up in the log. Git's own objects are
// named by nothing but their hashes, which say what's in them.
func withoutPath(err error) string {
	switch {
	case errors.Is(err, errIndex), errors.Is(err, errTooMany):
		return err.Error()
	case errors.Is(err, fs.ErrPermission):
		return "denied"
	default:
		return "unreadable"
	}
}

func (r *repository) read() (*tracked, error) {
	var err error
	if r.format, err = lastcommit.FormatOf(r.settings); err != nil {
		return nil, err //nolint:wrapcheck // load says what failed.
	}
	index := &gitIndex{top: &tracked{}}
	info, err := os.Stat(filepath.Join(r.Own, "index"))
	switch {
	case err == nil:
		r.indexed = info.ModTime()
		data, err := r.ReadIndex()
		if err != nil {
			return nil, err //nolint:wrapcheck // The same.
		}
		if index, err = readIndex(data, r.format.Size()); err != nil {
			return nil, err
		}
	case !errors.Is(err, fs.ErrNotExist):
		return nil, err //nolint:wrapcheck // The same.
	}
	head, err := r.Head(r.settings)
	if errors.Is(err, repositories.ErrNoCommit) {
		index.top.markNew()
		return index.top, nil
	}
	if err != nil {
		return nil, err //nolint:wrapcheck // The same.
	}
	objects, err := lastcommit.OpenObjects(r.Repository, r.settings)
	if err != nil {
		return nil, err //nolint:wrapcheck // The same.
	}
	defer objects.Close()
	top, err := objects.TopOf(head)
	if err != nil {
		return nil, err //nolint:wrapcheck // The same.
	}
	r.head = head
	return index.top, (&committed{objects: objects}).compare(index.top, index.known, top)
}

// relative is a path in the repository, from its top.
func (r *repository) relative(path string) string {
	return strings.TrimPrefix(strings.TrimPrefix(path, r.Top), "/")
}
