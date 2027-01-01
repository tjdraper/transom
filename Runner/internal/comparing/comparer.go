// Package comparing finds which of a project's files differ from the last commit, as git status does,
// for the file tree. It never runs Git, or anything a repository names, so it works in projects nobody
// has trusted. Nothing is compared while nobody is listening.
package comparing

import (
	"log/slog"
	"maps"
	"slices"
	"sync"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/ignoring"
	"github.com/tjdraper/transom/Runner/internal/repositories"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

// Mark is how a file differs from the last commit. A folder has the strongest of those in it.
type Mark int

const (
	// None is for a file that's the same, or that's ignored, or in no repository.
	None Mark = iota
	// New is for a file that isn't in the last commit.
	New
	// Changed is for one that's another there, and for a folder that a committed file is gone from.
	Changed
)

// Comparer compares the projects that someone is listening to.
type Comparer struct {
	Access  *access.Access
	User    *repositories.User
	Rules   *ignoring.Finder
	Watcher *watching.Watcher
	Log     *slog.Logger

	mu   sync.Mutex
	open map[string]*project
}

// Listener hears when a project's marks may be others.
type Listener struct {
	project *project
	tell    func()
	close   func()
}

// Listen starts comparing the project at root, unless it's being compared already. tell is called after
// each comparison, and mustn't wait or close the listener. What changes in the project has to be passed
// to Hear.
func (c *Comparer) Listen(root string, tell func()) *Listener {
	c.mu.Lock()
	defer c.mu.Unlock()
	known := c.open[root]
	if known == nil {
		known = newProject(root, c)
		if c.open == nil {
			c.open = map[string]*project{}
		}
		c.open[root] = known
	}
	listener := &Listener{project: known, tell: tell}
	known.waiting.Lock()
	defer known.waiting.Unlock()
	known.listeners[listener] = struct{}{}
	if known.isFirstLookFinished {
		tell()
	}
	listener.close = sync.OnceFunc(func() { c.leave(root, listener) })
	return listener
}

func (c *Comparer) leave(root string, listener *Listener) {
	c.mu.Lock()
	defer c.mu.Unlock()
	known := listener.project
	known.waiting.Lock()
	defer known.waiting.Unlock()
	delete(known.listeners, listener)
	if len(known.listeners) == 0 {
		known.stop()
		delete(c.open, root)
	}
}

// Close stops listening. The project is compared until nobody does.
func (l *Listener) Close() {
	l.close()
}

// Hear takes a change that was noticed in the project.
func (l *Listener) Hear(change watching.TreeChange) {
	l.project.hear(change)
}

// In gives the names directly in a folder that are changed, and those that are new. It waits for a
// comparison that's running, and isReady is false until the first has finished.
func (l *Listener) In(folder string) (changed, added []string, isReady bool) {
	p := l.project
	p.looking.RLock()
	defer p.looking.RUnlock()
	p.waiting.Lock()
	isReady = p.isFirstLookFinished && p.ctx.Err() == nil
	p.waiting.Unlock()
	if !isReady {
		return nil, nil, false
	}
	found := p.folderAt(folder)
	if found == nil {
		return nil, nil, true
	}
	marks := maps.Clone(found.marks)
	for name, below := range found.folders {
		if below.total != None {
			if marks == nil {
				marks = map[string]Mark{}
			}
			marks[name] = below.total
		}
	}
	for _, name := range slices.Sorted(maps.Keys(marks)) {
		if marks[name] == Changed {
			changed = append(changed, name)
		} else {
			added = append(added, name)
		}
	}
	return changed, added, true
}
