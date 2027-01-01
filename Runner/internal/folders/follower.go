package folders

import (
	"context"
	"encoding/json"
	"errors"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

const (
	// answerRoom is what an answer needs besides its folders.
	answerRoom = 64 << 10

	// gathers is how long changes are gathered into one notification.
	gathers = 50 * time.Millisecond
)

// Follower lists folders for one client, and tells it when the ones it follows change.
type Follower struct {
	lister  *Lister
	watcher *watching.Watcher
	tell    func(paths []string)

	ctx     context.Context
	stop    context.CancelFunc
	changed chan struct{}

	mu       sync.Mutex
	started  bool
	followed map[string]*followed
}

// followed is one folder the client follows.
type followed struct {
	path string
	// real is its path with no links, as a project's changes have it.
	real string
	stop func()
	// revision is what the client has, or was last told it doesn't have. It's empty until the first
	// listing is done.
	revision string
	isDirty  bool
	// isGone is whether the folder was replaced, so the watch is on the old one.
	isGone bool
}

// NewFollower makes one that follows nothing. It calls tell from one goroutine.
func NewFollower(lister *Lister, watcher *watching.Watcher, tell func(paths []string)) *Follower {
	f := &Follower{lister: lister, watcher: watcher, tell: tell, changed: make(chan struct{}, 1), followed: map[string]*followed{}}
	f.ctx, f.stop = context.WithCancel(context.Background())
	return f
}

// Close stops following everything.
func (f *Follower) Close() {
	f.stop()
	f.mu.Lock()
	defer f.mu.Unlock()
	for path := range f.followed {
		f.drop(path)
	}
}

// List answers folders/list. A folder that would make the answer too large for one message is
// refused, and the others are still answered.
func (f *Follower) List(ctx context.Context, asked protocol.ListFolders) (protocol.ListFoldersResult, *protocol.Error) {
	result := protocol.ListFoldersResult{Folders: []protocol.Folder{}}
	for _, folder := range asked.Folders {
		if !filepath.IsAbs(folder.Path) {
			return result, protocol.InvalidParams()
		}
	}
	room := protocol.MaxMessageSize - answerRoom
	for _, known := range asked.Folders {
		listed := f.list(ctx, known, asked.Follow)
		if ctx.Err() != nil {
			return result, protocol.Cancelled()
		}
		body, err := json.Marshal(listed)
		if err != nil {
			return result, protocol.Failed()
		}
		if len(body) > room {
			if asked.Follow {
				f.Unfollow([]string{known.Path})
			}
			listed = protocol.Folder{Path: known.Path, Error: protocol.Unreadable("tooLarge", "The folder holds too much to list.")}
		} else {
			room -= len(body)
		}
		result.Folders = append(result.Folders, listed)
	}
	return result, nil
}

func (f *Follower) list(ctx context.Context, known protocol.KnownFolder, follow bool) protocol.Folder {
	listed := protocol.Folder{Path: known.Path}
	var following *followed
	// It's opened before it's watched, since macOS may have to ask about it.
	if follow {
		if refusal := f.lister.access.Reach(ctx, known.Path); refusal != nil {
			listed.Error = refusal
			return listed
		}
		// It's watched before it's listed, so a change in between isn't missed.
		following, listed.NotWatched = f.follow(known.Path)
	}
	entries, refusal := f.lister.List(ctx, known.Path)
	if refusal != nil {
		// The client may be following it by another listing, which this one being cancelled says nothing of.
		if follow && ctx.Err() == nil {
			f.Unfollow([]string{known.Path})
		}
		listed.Error, listed.NotWatched = refusal, nil
		return listed
	}
	listed.Revision = revisionOf(entries)
	if following != nil {
		f.mu.Lock()
		following.revision = listed.Revision
		if following.isDirty {
			f.signal()
		}
		f.mu.Unlock()
	}
	if listed.Revision == known.Revision {
		listed.Unchanged = true
	} else {
		listed.Entries = entries
	}
	return listed
}

func (f *Follower) follow(path string) (*followed, *protocol.NotWatched) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.ctx.Err() != nil {
		return nil, nil
	}
	if already := f.followed[path]; already != nil && !already.isGone {
		return already, nil
	}
	f.drop(path)
	following := &followed{path: path, real: path}
	if resolved, err := filepath.EvalSymlinks(path); err == nil {
		following.real = resolved
	}
	stop, err := f.watch(following)
	if err != nil {
		var limit *watching.LimitError
		switch {
		case errors.As(err, &limit):
			return nil, &protocol.NotWatched{Reason: "tooMany", Setting: limit.Setting}
		default:
			return nil, &protocol.NotWatched{Reason: "unavailable"}
		}
	}
	following.stop = stop
	f.followed[path] = following
	if !f.started {
		f.started = true
		go f.gather()
	}
	return following, nil
}

func (f *Follower) watch(following *followed) (stop func(), err error) {
	return f.watcher.Folder(following.path, func(event watching.FolderEvent) {
		f.mu.Lock()
		defer f.mu.Unlock()
		if event == watching.Gone {
			following.isGone = true
		}
		following.isDirty = true
		f.signal()
	})
}

// Unfollow stops following folders.
func (f *Follower) Unfollow(paths []string) {
	f.mu.Lock()
	defer f.mu.Unlock()
	for _, path := range paths {
		f.drop(path)
	}
}

// Followed is a folder the client follows. Real is its path with no links.
type Followed struct {
	Path, Real string
}

// Followed are the ones it follows now, in order.
func (f *Follower) Followed() []Followed {
	f.mu.Lock()
	defer f.mu.Unlock()
	folders := make([]Followed, 0, len(f.followed))
	for _, following := range f.followed {
		folders = append(folders, Followed{Path: following.path, Real: following.real})
	}
	slices.SortFunc(folders, func(a, b Followed) int { return strings.Compare(a.Path, b.Path) })
	return folders
}

// RulesChanged looks again at the followed folders in one where other things may be ignored now.
func (f *Follower) RulesChanged(folder string) {
	f.mu.Lock()
	defer f.mu.Unlock()
	for _, following := range f.followed {
		if watching.IsWithin(folder, following.real) {
			following.isDirty = true
			f.signal()
		}
	}
}

// drop needs the lock.
func (f *Follower) drop(path string) {
	if following := f.followed[path]; following != nil {
		following.stop()
		delete(f.followed, path)
	}
}

func (f *Follower) signal() {
	select {
	case f.changed <- struct{}{}:
	default:
	}
}

func (f *Follower) gather() {
	for {
		select {
		case <-f.changed:
		case <-f.ctx.Done():
			return
		}
		select {
		case <-time.After(gathers):
		case <-f.ctx.Done():
			return
		}
		if paths := f.look(); len(paths) > 0 && f.ctx.Err() == nil {
			f.tell(paths)
		}
	}
}

// look lists the folders something happened in, and finds the ones the client doesn't have as they are.
func (f *Follower) look() []string {
	f.mu.Lock()
	var dirty []*followed
	for _, following := range f.followed {
		if following.isDirty && following.revision != "" {
			following.isDirty = false
			dirty = append(dirty, following)
		}
	}
	f.mu.Unlock()

	var paths []string
	for _, following := range dirty {
		f.mu.Lock()
		if following.isGone {
			f.replace(following)
		}
		f.mu.Unlock()
		entries, refusal := f.lister.List(f.ctx, following.path)
		f.mu.Lock()
		if f.followed[following.path] == following {
			if refusal != nil {
				// The client lists it again, and learns why.
				f.drop(following.path)
				paths = append(paths, following.path)
			} else if revision := revisionOf(entries); revision != following.revision {
				following.revision = revision
				paths = append(paths, following.path)
			}
		}
		f.mu.Unlock()
	}
	slices.Sort(paths)
	return paths
}

// replace watches the folder that has taken a deleted one's place, if there is one. It needs the lock.
func (f *Follower) replace(following *followed) {
	if f.followed[following.path] != following {
		return
	}
	stop, err := f.watch(following)
	if err != nil {
		return
	}
	following.stop()
	following.stop, following.isGone = stop, false
}
