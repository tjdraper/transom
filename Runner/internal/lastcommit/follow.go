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
	following := &following{
		reader: r, watcher: watcher, repository: repository, log: log,
		changed: make(chan struct{}, 1), stops: map[string]func(){},
	}
	following.watch()
	last := following.head()
	go func() {
		defer following.stop()
		for {
			select {
			case <-following.changed:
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
			following.watch()
			if head := following.head(); head != last {
				last = head
				tell()
			}
		}
	}()
}

type following struct {
	reader     *Reader
	watcher    *watching.Watcher
	repository repositories.Repository
	log        *slog.Logger
	changed    chan struct{}
	stops      map[string]func()
}

func (f *following) head() string {
	head, err := f.repository.Head(f.reader.User.Of(f.repository))
	if err != nil {
		return err.Error()
	}
	return head
}

// watch looks at every folder afresh, since one that was replaced has the same path.
func (f *following) watch() {
	folders := f.repository.HeadFolders()
	next := map[string]func(){}
	for _, folder := range folders {
		stop, err := f.watcher.Folder(folder, func(watching.FolderEvent) {
			select {
			case f.changed <- struct{}{}:
			default:
			}
		})
		if err != nil {
			f.log.Warn("a repository can't be watched for new commits", "limited", watching.IsLimit(err))
			continue
		}
		next[folder] = stop
	}
	f.stop()
	f.stops = next
}

func (f *following) stop() {
	for _, stop := range f.stops {
		stop()
	}
	f.stops = nil
}
