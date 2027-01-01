package lastcommit

import (
	"context"
	"log/slog"
	"time"

	"github.com/tjdraper/transom/Runner/internal/repositories"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

// settles is how long Git gets to finish what it's writing, since one command changes several files.
const settles = 50 * time.Millisecond

// Follow calls tell whenever the repository's last commit is a different one, until ctx is cancelled.
// It has started listening by the time it returns.
func (r *Reader) Follow(ctx context.Context, watcher *watching.Watcher, repository repositories.Repository, log *slog.Logger, tell func()) {
	changed := make(chan struct{}, 1)
	watch := NewWatch(watcher, repository, log, func() {
		select {
		case changed <- struct{}{}:
		default:
		}
	})
	last := r.head(repository)
	go func() {
		defer watch.Stop()
		for {
			select {
			case <-changed:
			case <-ctx.Done():
				return
			}
			select {
			case <-time.After(settles):
			case <-ctx.Done():
				return
			}
			// A new branch can be in other folders. They're watched before the commit is read, so one
			// made meanwhile isn't missed.
			watch.Renew()
			if head := r.head(repository); head != last {
				last = head
				tell()
			}
		}
	}()
}

func (r *Reader) head(repository repositories.Repository) string {
	head, err := repository.Head(r.User.Of(repository))
	if err != nil {
		return err.Error()
	}
	return head
}

// Watch hears of every change to a repository's last commit, its index, and its settings, and of some
// that are nothing.
type Watch struct {
	watcher    *watching.Watcher
	repository repositories.Repository
	log        *slog.Logger
	hear       func()
	stops      []func()
}

// NewWatch starts listening. hear mustn't wait, or stop the watch.
func NewWatch(watcher *watching.Watcher, repository repositories.Repository, log *slog.Logger, hear func()) *Watch {
	w := &Watch{watcher: watcher, repository: repository, log: log, hear: hear}
	w.Renew()
	return w
}

// Renew looks at every folder afresh, since a new branch can be in others, and one that was replaced
// has the same path.
func (w *Watch) Renew() {
	var next []func()
	for _, folder := range w.repository.HeadFolders() {
		stop, err := w.watcher.Folder(folder, func(watching.FolderEvent) { w.hear() })
		if err != nil {
			w.log.Warn("a repository can't be watched for new commits", "limited", watching.IsLimit(err))
			continue
		}
		next = append(next, stop)
	}
	w.Stop()
	w.stops = next
}

// Stop stops listening.
func (w *Watch) Stop() {
	for _, stop := range w.stops {
		stop()
	}
	w.stops = nil
}
