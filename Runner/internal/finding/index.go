package finding

import (
	"context"
	"log/slog"
	"maps"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/ignoring"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/walking"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

const (
	// checksAfter is how old the last look at every folder's time can be when a search starts another.
	// It finds what isn't watched: ignored folders, network disks, and a project over Linux's limit.
	checksAfter = 5 * time.Second

	// forgetsAfter is how long the names of ignored files are kept unused. There can be hundreds of
	// thousands.
	forgetsAfter = 5 * time.Minute

	// changedAtMost is how many changed folders are remembered before it's quicker to start again.
	changedAtMost = 5000
)

// index is the names of a project's files. Nothing is read until a search needs it.
type index struct {
	root   string
	access *access.Access
	rules  *ignoring.Finder
	log    *slog.Logger
	ctx    context.Context
	stop   context.CancelFunc

	// folders is only for the update that's running.
	folders map[string]*folder

	mu sync.Mutex
	// updating closes once the update that's running is done. It's nil when none is.
	updating chan struct{}
	// changed are the folders to read again. For true, everything below them is too.
	changed    map[string]bool
	isBuilt    bool
	hasIgnored bool
	visible    []*folder
	ignored    []*folder
	isChecking bool
	checkedAt  time.Time
	usedAt     time.Time
	forgetting *time.Timer
}

// folder is never changed once a search can see it. Its path is relative to the project, and ends with
// a slash unless it's the project's own.
type folder struct {
	path         string
	letters      letters
	files        []file
	ignoredFiles []file
	folders      []walking.Item
	rules        *ignoring.Rules
	modified     time.Time
	stamp        string
}

type file struct {
	name    string
	letters letters
}

func newIndex(root string, reached *access.Access, rules *ignoring.Finder, log *slog.Logger) *index {
	i := &index{root: root, access: reached, rules: rules, log: log, folders: map[string]*folder{}, changed: map[string]bool{}}
	i.ctx, i.stop = context.WithCancel(context.Background())
	return i
}

func (i *index) close() {
	i.stop()
	i.mu.Lock()
	defer i.mu.Unlock()
	if i.forgetting != nil {
		i.forgetting.Stop()
	}
}

// hear remembers what changed, for the next search.
func (i *index) hear(change watching.TreeChange) {
	path, isInside := i.relative(change.Folder)
	if !isInside {
		return
	}
	switch change.Event {
	case watching.InFolder, watching.RulesChanged:
		// Often its rules only may have changed. Reading it again tells, by its stamp.
		i.mark(path, false)
	case watching.Below:
		i.mark(path, true)
	case watching.RootGone:
		i.mark("", true)
	case watching.GaveUp:
	}
}

func (i *index) relative(path string) (relative string, isInside bool) {
	if path == i.root {
		return "", true
	}
	if !watching.IsWithin(i.root, path) {
		return "", false
	}
	return strings.TrimPrefix(path[len(i.root):], "/") + "/", true
}

func (i *index) absolute(path string) string {
	return filepath.Join(i.root, path)
}

func (i *index) mark(path string, isWhole bool) {
	i.mu.Lock()
	defer i.mu.Unlock()
	if !i.isBuilt && i.updating == nil {
		return
	}
	if len(i.changed) >= changedAtMost {
		i.changed = map[string]bool{"": true}
	}
	i.changed[path] = i.changed[path] || isWhole
}

// current gives the folders as they are now.
func (i *index) current(ctx context.Context, withIgnored bool) ([]*folder, *protocol.Error) {
	i.mu.Lock()
	defer i.mu.Unlock()
	if withIgnored {
		i.keepIgnored()
	}
	// The update that's running can have started before the last change. The one after it can't have, and
	// a file that's always being written mustn't keep a search waiting for ever.
	for waits := 0; ; waits++ {
		hasAll := i.isBuilt && (i.hasIgnored || !withIgnored)
		if hasAll && (len(i.changed) == 0 || waits >= 2) {
			break
		}
		done := i.update(withIgnored)
		i.mu.Unlock()
		select {
		case <-done:
		case <-ctx.Done():
		case <-i.ctx.Done():
		}
		i.mu.Lock()
		if ctx.Err() != nil || i.ctx.Err() != nil {
			return nil, protocol.Cancelled()
		}
	}
	i.check(withIgnored)
	if withIgnored {
		return slices.Concat(i.visible, i.ignored), nil
	}
	return i.visible, nil
}

// keepIgnored puts off forgetting the ignored files. It needs the lock.
func (i *index) keepIgnored() {
	i.usedAt = time.Now()
	if i.forgetting != nil {
		return
	}
	i.forgetting = time.AfterFunc(forgetsAfter, i.forgetIgnored)
}

func (i *index) forgetIgnored() {
	i.mu.Lock()
	defer i.mu.Unlock()
	if i.ctx.Err() != nil {
		return
	}
	if left := forgetsAfter - time.Since(i.usedAt); left > 0 || i.updating != nil {
		i.forgetting.Reset(max(left, time.Minute))
		return
	}
	i.forgetting = nil
	i.hasIgnored, i.ignored = false, nil
	maps.DeleteFunc(i.folders, func(_ string, f *folder) bool { return f.rules.IgnoresEverything() })
}

// update starts one unless it's running. It goes on when the search that wanted it is cancelled, since
// the next letter typed wants it too. It needs the lock.
func (i *index) update(withIgnored bool) (done chan struct{}) {
	if i.updating != nil {
		return i.updating
	}
	done = make(chan struct{})
	i.updating = done
	changed, isBuilt := i.changed, i.isBuilt
	i.changed = map[string]bool{}
	needsIgnored := withIgnored && !i.hasIgnored
	hasIgnored := i.hasIgnored
	if !isBuilt {
		i.checkedAt = time.Now()
	}
	go func() {
		defer close(done)
		started := time.Now()
		if !isBuilt {
			changed = map[string]bool{"": true}
		}
		i.readAgain(changed, hasIgnored)
		if needsIgnored {
			i.readIgnored()
		}
		if !isBuilt || needsIgnored {
			i.log.Info("listed a project's files to search", "folders", len(i.folders), "withIgnored", needsIgnored,
				"took", time.Since(started).Round(time.Millisecond))
		}
		i.publish(hasIgnored || needsIgnored)
	}()
	return done
}

func (i *index) publish(hasIgnored bool) {
	var visible, ignored []*folder
	for _, known := range i.folders {
		if known.rules.IgnoresEverything() {
			ignored = append(ignored, known)
		} else {
			visible = append(visible, known)
		}
	}
	i.mu.Lock()
	defer i.mu.Unlock()
	i.updating = nil
	if i.ctx.Err() == nil {
		i.visible, i.ignored, i.isBuilt, i.hasIgnored = visible, ignored, true, hasIgnored
	}
}

// place is a folder to read.
type place struct {
	path  string
	rules *ignoring.Rules
}

func (i *index) readAgain(changed map[string]bool, withIgnored bool) {
	var places []place
	whole := ""
	hasWhole := false
	// Those above come first, since reading one whole takes care of the ones in it.
	for _, path := range slices.Sorted(maps.Keys(changed)) {
		if hasWhole && strings.HasPrefix(path, whole) {
			continue
		}
		before := i.folders[path]
		if before == nil && path != "" {
			// It's new, and the folder it's in has changed too, or it's in one that's left out.
			continue
		}
		isWhole := changed[path] || before == nil
		if !isWhole {
			now, ok := i.read(place{path: path, rules: before.rules})
			if ok && now.stamp == before.stamp {
				places = append(places, i.replace(before, now, withIgnored)...)
				continue
			}
			isWhole = true
		}
		if isWhole {
			whole, hasWhole = path, true
			i.forget(path)
			if rules := i.rulesOf(path); rules != nil && (withIgnored || !rules.IgnoresEverything()) {
				places = append(places, place{path: path, rules: rules})
			}
		}
	}
	i.walk(places, withIgnored)
}

func (i *index) rulesOf(path string) *ignoring.Rules {
	if path == "" {
		return i.rules.For(i.root)
	}
	above, name := filepath.Split(strings.TrimSuffix(path, "/"))
	if known := i.folders[above]; known != nil {
		return walking.RulesBelow(known.rules, name)
	}
	return nil
}

// replace puts a folder's new names in place of its old ones, and gives the folders in it to read.
func (i *index) replace(before, now *folder, withIgnored bool) []place {
	i.folders[now.path] = now
	isStill := map[walking.Item]bool{}
	for _, below := range now.folders {
		isStill[below] = true
	}
	for _, below := range before.folders {
		if !isStill[below] {
			i.forget(now.path + below.Name + "/")
		}
	}
	return slices.DeleteFunc(i.below(now, withIgnored), func(p place) bool { return i.folders[p.path] != nil })
}

func (i *index) below(f *folder, withIgnored bool) []place {
	var places []place
	for _, item := range f.folders {
		if withIgnored || !item.IsIgnored {
			places = append(places, place{path: f.path + item.Name + "/", rules: walking.RulesBelow(f.rules, item.Name)})
		}
	}
	return places
}

func (i *index) forget(path string) {
	known := i.folders[path]
	if known == nil {
		return
	}
	delete(i.folders, path)
	for _, item := range known.folders {
		i.forget(path + item.Name + "/")
	}
}

func (i *index) readIgnored() {
	var places []place
	for _, known := range i.folders {
		for _, below := range i.below(known, true) {
			if i.folders[below.path] == nil {
				places = append(places, below)
			}
		}
	}
	i.walk(places, true)
}

func (i *index) walk(places []place, withIgnored bool) {
	if len(places) == 0 {
		return
	}
	var mu sync.Mutex
	found := map[string]*folder{}
	walking.Spread(i.ctx, places, func(p place) []place {
		read, ok := i.read(p)
		if !ok {
			return nil
		}
		mu.Lock()
		found[p.path] = read
		mu.Unlock()
		return i.below(read, withIgnored)
	})
	mu.Lock()
	defer mu.Unlock()
	maps.Copy(i.folders, found)
}

// read lists one folder. One that can't be read has nothing to find.
func (i *index) read(p place) (*folder, bool) {
	path := i.absolute(p.path)
	now := &folder{path: p.path, letters: lettersOf(p.path), rules: p.rules}
	// These are taken first, so a change meanwhile still looks like one.
	now.modified, now.stamp = i.stateOf(p)
	listed, err := walking.Read(i.ctx, i.access, path, p.rules)
	if err != nil {
		return nil, false
	}
	now.folders = slices.Clip(listed.Folders)
	// The names are kept side by side, since a search reads all of them.
	var together strings.Builder
	for _, item := range listed.Files {
		together.WriteString(item.Name)
	}
	names := together.String()
	for _, item := range listed.Files {
		name := names[:len(item.Name)]
		names = names[len(name):]
		if !item.IsFile(path) {
			continue
		}
		added := file{name: name, letters: lettersOf(name)}
		if item.IsIgnored {
			now.ignoredFiles = append(now.ignoredFiles, added)
		} else {
			now.files = append(now.files, added)
		}
	}
	now.files, now.ignoredFiles = slices.Clip(now.files), slices.Clip(now.ignoredFiles)
	return now, true
}

func (i *index) stateOf(p place) (modified time.Time, stamp string) {
	path := i.absolute(p.path)
	if info, err := os.Lstat(path); err == nil {
		modified = info.ModTime()
	}
	if !p.rules.IgnoresEverything() {
		stamp = ignoring.Stamp(path)
	}
	return modified, stamp
}

// check looks for folders that changed unheard, beside the search that wants to know. It needs the
// lock.
func (i *index) check(withIgnored bool) {
	if i.isChecking || time.Since(i.checkedAt) < checksAfter {
		return
	}
	i.isChecking = true
	folders := i.visible
	if withIgnored {
		folders = slices.Concat(i.visible, i.ignored)
	}
	go func() {
		walking.Spread(i.ctx, slices.Collect(slices.Chunk(folders, 64)), func(some []*folder) [][]*folder {
			for _, known := range some {
				modified, stamp := i.stateOf(place{path: known.path, rules: known.rules})
				if stamp != known.stamp || !modified.Equal(known.modified) {
					i.mark(known.path, false)
				}
			}
			return nil
		})
		i.mu.Lock()
		defer i.mu.Unlock()
		i.isChecking, i.checkedAt = false, time.Now()
		if len(i.changed) > 0 && i.ctx.Err() == nil {
			i.update(false)
		}
	}()
}
