package projects

import (
	"context"
	"path/filepath"
	"sync"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

// openProject is a project that some connection has open. All of them share one watch.
type openProject struct {
	store *Store
	path  string
	stop  context.CancelFunc

	mu        sync.Mutex
	listeners map[*Listener]struct{}
	unwatched *protocol.NotWatched
}

// Listener hears what changes in a project one connection has open.
type Listener struct {
	Project protocol.Project
	tell    func(watching.TreeChange)
	close   func()
}

// Close stops listening. The project is watched until nobody does.
func (l *Listener) Close() {
	l.close()
}

// Open starts watching a project for one connection. tell mustn't wait, or close the listener.
func (s *Store) Open(ctx context.Context, id string, tell func(watching.TreeChange)) (*Listener, *protocol.Error) {
	s.mu.Lock()
	index := s.find(id)
	if index < 0 {
		s.mu.Unlock()
		return nil, noProject()
	}
	project := s.projects[index]
	s.mu.Unlock()

	// This is what makes macOS ask about the folder.
	refusal := s.access.Reach(ctx, project.Path)
	if ctx.Err() != nil {
		return nil, protocol.Cancelled()
	}

	s.mu.Lock()
	if index = s.find(id); index < 0 {
		s.mu.Unlock()
		return nil, noProject()
	}
	projects := append([]saved(nil), s.projects...)
	projects[index].OpenedAt = time.Now().UTC()
	project = projects[index]
	// Opening it matters more than remembering when.
	_ = s.save(projects)
	s.refused[id] = refusal != nil
	listener := &Listener{tell: tell, close: func() {}}
	if refusal == nil {
		listener.close = s.listen(id, project.Path, listener)
	}
	changed := s.changed
	s.mu.Unlock()
	changed()
	listener.Project = s.describe(ctx, project)
	return listener, nil
}

// listen needs the lock.
func (s *Store) listen(id, path string, listener *Listener) (stop func()) {
	open := s.open[id]
	if open == nil {
		ctx, cancel := context.WithCancel(context.Background())
		open = &openProject{store: s, path: path, stop: cancel, listeners: map[*Listener]struct{}{}}
		s.open[id] = open
		s.watching.Go(func() { open.watch(ctx) })
	}
	open.mu.Lock()
	defer open.mu.Unlock()
	open.listeners[listener] = struct{}{}
	return sync.OnceFunc(func() {
		s.mu.Lock()
		defer s.mu.Unlock()
		open.mu.Lock()
		defer open.mu.Unlock()
		delete(open.listeners, listener)
		if len(open.listeners) == 0 {
			open.stop()
			if s.open[id] == open {
				delete(s.open, id)
			}
		}
	})
}

func (o *openProject) notWatched() *protocol.NotWatched {
	o.mu.Lock()
	defer o.mu.Unlock()
	return o.unwatched
}

// watch goes on until nobody has the project open, through its folder going away and coming back.
func (o *openProject) watch(ctx context.Context) {
	o.store.log.Info("started watching a project")
	defer o.store.log.Info("stopped watching a project")
	for {
		gone := make(chan struct{}, 1)
		stop, err := o.store.watcher.Tree(o.path, o.store.rules, func(change watching.TreeChange) {
			switch change.Event {
			case watching.RootGone:
				select {
				case gone <- struct{}{}:
				default:
				}
			case watching.GaveUp:
				o.giveUp(&protocol.NotWatched{Reason: "tooMany", Setting: change.Limit.Setting})
			default:
			}
			o.tellAll(change)
		})
		switch {
		case err == nil:
			select {
			case <-gone:
				stop()
			case <-ctx.Done():
				stop()
				return
			}
		case isFolder(o.path):
			o.store.log.Error("a project can't be watched", "error", err)
			o.giveUp(&protocol.NotWatched{Reason: "unavailable"})
			<-ctx.Done()
			return
		}
		o.store.log.Info("a project's folder is gone")
		o.announce()
		if !o.awaitFolder(ctx) {
			return
		}
		o.store.log.Info("a project's folder is back")
		o.announce()
		o.tellAll(watching.TreeChange{Event: watching.RulesChanged, Folder: o.path})
		o.tellAll(watching.TreeChange{Event: watching.Below, Folder: o.path})
	}
}

func (o *openProject) giveUp(why *protocol.NotWatched) {
	o.store.log.Warn("a project isn't watched", "reason", why.Reason, "setting", why.Setting)
	o.mu.Lock()
	o.unwatched = why
	o.mu.Unlock()
	o.announce()
}

func (o *openProject) announce() {
	o.store.mu.Lock()
	changed := o.store.changed
	o.store.mu.Unlock()
	changed()
}

func (o *openProject) tellAll(change watching.TreeChange) {
	o.mu.Lock()
	defer o.mu.Unlock()
	for listener := range o.listeners {
		listener.tell(change)
	}
}

// awaitFolder waits for the project's folder to come back, by watching the nearest one that's there.
func (o *openProject) awaitFolder(ctx context.Context) bool {
	for {
		nearest := filepath.Dir(o.path)
		for !isFolder(nearest) && nearest != filepath.Dir(nearest) {
			nearest = filepath.Dir(nearest)
		}
		changed := make(chan struct{}, 1)
		stop, err := o.store.watcher.Folder(nearest, func(watching.FolderEvent) {
			select {
			case changed <- struct{}{}:
			default:
			}
		})
		if err != nil {
			if isFolder(nearest) {
				o.giveUp(&protocol.NotWatched{Reason: "unavailable"})
				<-ctx.Done()
				return false
			}
			// It went away too.
			continue
		}
		if isFolder(o.path) {
			stop()
			return true
		}
		// It may have changed since nearest was found, and before it was watched.
		if next := childToward(nearest, o.path); isFolder(next) {
			stop()
			continue
		}
		select {
		case <-changed:
			stop()
		case <-ctx.Done():
			stop()
			return false
		}
	}
}

// childToward is the folder in above that path is in.
func childToward(above, path string) string {
	for filepath.Dir(path) != above && filepath.Dir(path) != path {
		path = filepath.Dir(path)
	}
	return path
}
