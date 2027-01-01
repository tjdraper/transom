package watching

import (
	"errors"
	"os"
	"path/filepath"
	"sync"

	"golang.org/x/sys/unix"

	"github.com/tjdraper/transom/Runner/internal/ignoring"
)

// waitingAtMost is how many events can wait before it's quicker to look at the whole project again.
const waitingAtMost = 1 << 16

// tree watches each folder of a project that isn't ignored, since inotify takes one folder at a time.
type tree struct {
	watcher *Watcher
	root    string
	rules   *ignoring.Finder
	tell    func(TreeChange)

	mu      sync.Mutex
	changed *sync.Cond
	waiting []happening
	missed  bool
	// moved is whether a folder the project is in was renamed.
	moved   bool
	stopped bool
	done    chan struct{}

	// Only the goroutine that works uses these.
	top    *branch
	aboves []aboveRoot
}

// aboveRoot is a watch on a folder the project is in. The kernel says nothing of the project's own
// folder when one of those is renamed.
type aboveRoot struct {
	from   *instance
	folder *watched
}

type branch struct {
	above    *branch
	path     string
	rules    *ignoring.Rules
	from     *instance
	folder   *watched
	branches map[string]*branch
}

type happening struct {
	in   *branch
	mask uint32
	name string
}

// Tree watches the project at root, apart from what's ignored in it, until stop is called. It starts
// in the background, since a large project takes a while to go through. It calls tell from one
// goroutine, which mustn't wait or call stop.
func (w *Watcher) Tree(root string, rules *ignoring.Finder, tell func(TreeChange)) (stop func(), err error) {
	if _, err := os.Stat(root); err != nil {
		return nil, errGone
	}
	started := &tree{watcher: w, root: root, rules: rules, tell: tell, done: make(chan struct{})}
	started.changed = sync.NewCond(&started.mu)
	go started.work()
	return func() {
		started.mu.Lock()
		started.stopped = true
		started.changed.Signal()
		started.mu.Unlock()
		<-started.done
	}, nil
}

func (t *tree) work() {
	defer close(t.done)
	defer func() {
		t.drop(t.top)
		for _, above := range t.aboves {
			t.watcher.unwatch(above.from, above.folder)
		}
	}()
	t.watchAbove()
	if !t.grow(nil, "") {
		return
	}
	// Whoever read the project meanwhile may have missed something.
	t.tell(TreeChange{Event: Below, Folder: t.root})
	for {
		t.mu.Lock()
		for len(t.waiting) == 0 && !t.missed && !t.moved && !t.stopped {
			t.changed.Wait()
		}
		waiting, missed, moved, stopped := t.waiting, t.missed, t.moved, t.stopped
		t.waiting, t.missed, t.moved = nil, false, false
		t.mu.Unlock()
		if stopped {
			return
		}
		if moved {
			if _, err := os.Stat(t.root); err != nil {
				t.tell(TreeChange{Event: RootGone, Folder: t.root})
				return
			}
		}
		if missed {
			t.drop(t.top)
			t.top = nil
			if !t.grow(nil, "") {
				return
			}
			t.tell(TreeChange{Event: RulesChanged, Folder: t.root})
			t.tell(TreeChange{Event: Below, Folder: t.root})
			continue
		}
		for _, next := range waiting {
			if !t.take(next) {
				return
			}
		}
	}
}

func (t *tree) watchAbove() {
	for folder := t.root; folder != filepath.Dir(folder); {
		folder = filepath.Dir(folder)
		from, above, err := t.watcher.watch(folder, unix.IN_MOVE_SELF, func(mask uint32, _ string) {
			if mask&unix.IN_MOVE_SELF == 0 {
				return
			}
			t.mu.Lock()
			defer t.mu.Unlock()
			t.moved = true
			t.changed.Signal()
		})
		// One that can't be watched only means that renaming it isn't noticed.
		if err == nil {
			t.aboves = append(t.aboves, aboveRoot{from: from, folder: above})
		}
	}
}

func (t *tree) isStopped() bool {
	t.mu.Lock()
	defer t.mu.Unlock()
	return t.stopped
}

func (t *tree) hear(in *branch, mask uint32, name string) {
	t.mu.Lock()
	defer t.mu.Unlock()
	if mask&unix.IN_Q_OVERFLOW != 0 || len(t.waiting) >= waitingAtMost {
		t.waiting, t.missed = nil, true
	} else if !t.missed {
		t.waiting = append(t.waiting, happening{in: in, mask: mask, name: name})
	}
	t.changed.Signal()
}

// take acts on one event, and reports whether to go on.
func (t *tree) take(next happening) bool {
	in := next.in
	if in.folder == nil {
		// It was dropped after this happened.
		return true
	}
	if next.mask&gone != 0 {
		if in != t.top {
			// The folder it was in says so too, and knows whether another has taken its place.
			return true
		}
		t.tell(TreeChange{Event: RootGone, Folder: t.root})
		return false
	}
	path := filepath.Join(in.path, next.name)
	t.tell(TreeChange{Event: InFolder, Folder: in.path})
	if next.name == ".gitignore" || (next.name == ".git" && next.mask&entriesChanged != 0) {
		return t.growAgain(in)
	}
	if next.mask&unix.IN_ISDIR == 0 {
		return true
	}
	if old := in.branches[next.name]; old != nil {
		t.drop(old)
		delete(in.branches, next.name)
	}
	if next.mask&(unix.IN_CREATE|unix.IN_MOVED_TO) == 0 {
		return true
	}
	if !t.grow(in, next.name) {
		return false
	}
	if in.branches[next.name] != nil {
		// Things can have been made in it before it was watched.
		t.tell(TreeChange{Event: RulesChanged, Folder: path})
		t.tell(TreeChange{Event: Below, Folder: path})
	}
	return true
}

// growAgain goes by a folder's new rules.
func (t *tree) growAgain(in *branch) bool {
	above, name := in.above, filepath.Base(in.path)
	t.drop(in)
	if above == nil {
		t.top = nil
	} else {
		delete(above.branches, name)
	}
	if !t.grow(above, name) {
		return false
	}
	t.tell(TreeChange{Event: RulesChanged, Folder: in.path})
	return true
}

// grow watches a folder and everything below it, and reports whether to go on. Each is watched
// before it's read, so nothing made meanwhile is missed.
func (t *tree) grow(above *branch, name string) bool {
	added := &branch{above: above, path: t.root, branches: map[string]*branch{}}
	if above != nil {
		if above.rules.Ignores(name, true) {
			return true
		}
		added.path = filepath.Join(above.path, name)
	}
	// Without IN_DONT_FOLLOW, a folder replaced by a link would lead out of the project.
	from, folder, err := t.watcher.watch(added.path, watchedFor|unix.IN_DONT_FOLLOW, func(mask uint32, name string) { t.hear(added, mask, name) })
	var limit *LimitError
	switch {
	case errors.As(err, &limit):
		t.tell(TreeChange{Event: GaveUp, Folder: t.root, Limit: limit})
		return false
	case err != nil && above == nil:
		t.tell(TreeChange{Event: RootGone, Folder: t.root})
		return false
	case err != nil:
		// It's gone already, or can't be read, so there's nothing in it to follow.
		return true
	}
	added.from, added.folder = from, folder
	if above == nil {
		t.top = added
		added.rules = t.rules.For(t.root)
	} else {
		above.branches[name] = added
		added.rules = above.rules.Below(name)
	}
	entries, err := os.ReadDir(added.path)
	if err != nil {
		return true
	}
	for _, entry := range entries {
		if !entry.IsDir() {
			continue
		}
		if t.isStopped() {
			return false
		}
		if !t.grow(added, entry.Name()) {
			return false
		}
	}
	return true
}

func (t *tree) drop(from *branch) {
	if from == nil {
		return
	}
	for _, below := range from.branches {
		t.drop(below)
	}
	if from.folder != nil {
		t.watcher.unwatch(from.from, from.folder)
		from.folder = nil
	}
}
