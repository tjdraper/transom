package comparing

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
	"github.com/tjdraper/transom/Runner/internal/repositories"
	"github.com/tjdraper/transom/Runner/internal/walking"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

const (
	// gathers is how long changes are gathered before they're looked at, since one command changes many
	// files.
	gathers = 50 * time.Millisecond

	// restsFor is how many times as long as it took to look at some changes it waits before the next, so
	// a large file that's always being written doesn't keep a processor busy.
	restsFor = 4

	// changedAtMost is how many changed folders are remembered before it's quicker to start again.
	changedAtMost = 5000
)

// project is one that's being compared, for everyone who wants to know.
type project struct {
	root    string
	access  *access.Access
	user    *repositories.User
	watcher *watching.Watcher
	log     *slog.Logger
	ctx     context.Context
	stop    context.CancelFunc

	// rules are Git's own in a repository. In a project that's in none, they're the file tree's.
	rules *ignoring.Finder

	// wake has room for one, so waking never waits.
	wake chan struct{}

	waiting             sync.Mutex
	changed             changes
	hasNewsOfGit        bool
	listeners           map[*Listener]struct{}
	isFirstLookFinished bool

	// looking is held while the folders are changed, and the rest is only for whoever holds it.
	looking sync.RWMutex
	top     *folder
	// ignored are the ignored folders that Git has files in all the same.
	ignored map[*folder]bool
	// repositories are by their top folders. Those that read folders at the same time share the lock.
	finding      sync.Mutex
	repositories map[string]*repository
	// unfinished are the repositories that Git hasn't finished making, by their top folders, with how to
	// stop watching each.
	unfinished map[string]func()
}

// changes are the folders to read again, by their paths. For true, everything below one is too.
type changes map[string]bool

func (c changes) add(folder string, isWhole bool) {
	c[folder] = c[folder] || isWhole
}

func newProject(root string, c *Comparer) *project {
	p := &project{
		root: root, access: c.Access, user: c.User, watcher: c.Watcher, log: c.Log, wake: make(chan struct{}, 1),
		changed: changes{root: true}, listeners: map[*Listener]struct{}{},
		ignored: map[*folder]bool{}, repositories: map[string]*repository{}, unfinished: map[string]func(){},
	}
	p.ctx, p.stop = context.WithCancel(context.Background())
	p.rules = c.Rules
	p.wakeUp()
	go p.run()
	return p
}

func (p *project) wakeUp() {
	select {
	case p.wake <- struct{}{}:
	default:
	}
}

// hear remembers what changed.
func (p *project) hear(change watching.TreeChange) {
	isWhole := false
	switch change.Event {
	case watching.InFolder, watching.RulesChanged:
		// Often its rules only may have changed. Reading it again tells, by its stamp.
	case watching.Below, watching.RootGone:
		isWhole = true
	case watching.GaveUp:
		return
	}
	p.waiting.Lock()
	defer p.waiting.Unlock()
	if len(p.changed) >= changedAtMost {
		p.changed = changes{p.root: true}
	}
	p.changed.add(change.Folder, isWhole)
	p.wakeUp()
}

func (p *project) hearOfGit() {
	p.waiting.Lock()
	defer p.waiting.Unlock()
	p.hasNewsOfGit = true
	p.wakeUp()
}

func (p *project) run() {
	defer p.letGo()
	for isFirst := true; ; isFirst = false {
		select {
		case <-p.wake:
		case <-p.ctx.Done():
			return
		}
		if !isFirst && !p.pause(gathers) {
			return
		}
		started := time.Now()
		folders := p.look()
		took := time.Since(started)
		if p.ctx.Err() != nil {
			return
		}
		if isFirst {
			p.log.Info("compared a project with its last commit", "folders", folders, "took", took.Round(time.Millisecond))
		}
		p.tell()
		if !isFirst && !p.pause(restsFor*took) {
			return
		}
	}
}

func (p *project) pause(length time.Duration) bool {
	timer := time.NewTimer(length)
	defer timer.Stop()
	select {
	case <-timer.C:
		return true
	case <-p.ctx.Done():
		return false
	}
}

func (p *project) letGo() {
	p.looking.Lock()
	defer p.looking.Unlock()
	p.finding.Lock()
	defer p.finding.Unlock()
	for _, repository := range p.repositories {
		repository.stopListening()
	}
	for _, stop := range p.unfinished {
		stop()
	}
}

func (p *project) tell() {
	p.waiting.Lock()
	defer p.waiting.Unlock()
	p.isFirstLookFinished = true
	for listener := range p.listeners {
		listener.tell()
	}
}

// look reads what changed, and gives how many folders that took.
func (p *project) look() int {
	p.waiting.Lock()
	changed, hasNewsOfGit := p.changed, p.hasNewsOfGit
	p.changed, p.hasNewsOfGit = changes{}, false
	p.waiting.Unlock()

	p.looking.Lock()
	defer p.looking.Unlock()
	// This comes first, since starting again forgets which repository each folder is in.
	if p.top != nil && hasNewsOfGit {
		p.loadRepositories(changed)
	}
	if p.top == nil || changed[p.root] {
		p.startAgain()
	}
	for ignored := range p.ignored {
		// Nothing tells of a change in one, so each is looked at whenever anything else has changed.
		changed.add(ignored.path, false)
	}
	read := p.readAgain(changed)
	if p.ctx.Err() != nil {
		return 0
	}
	p.dropRepositories()
	p.findIgnored(read)
	p.sumUp(read)
	p.listen()
	return len(read)
}

// readAgain reads the folders that changed, those nearest the top first. Ones at the same depth have
// nothing to do with one another, so they're read at the same time.
func (p *project) readAgain(changed changes) map[*folder]bool {
	byDepth := map[int][]string{}
	for path := range changed {
		depth := strings.Count(path, "/")
		byDepth[depth] = append(byDepth[depth], path)
	}
	// For true, everything below it was read too.
	read := map[*folder]bool{}
	for _, depth := range slices.Sorted(maps.Keys(byDepth)) {
		var level []reading
		for _, path := range byDepth[depth] {
			// One that isn't known is new, and the folder it's in has changed too, or it's ignored.
			found := p.folderAt(path)
			if found == nil {
				continue
			}
			if wasWhole, wasRead := read[found]; !wasRead || (changed[path] && !wasWhole) {
				level = append(level, reading{folder: found, isWhole: changed[path]})
			}
		}
		p.walk(level, read)
		if p.ctx.Err() != nil {
			break
		}
	}
	return read
}

func (p *project) startAgain() {
	top := &folder{name: filepath.Base(p.root), path: p.root}
	if p.top != nil {
		// What was found in its files still holds while they're the same.
		top.folders, top.reads = p.top.folders, p.top.reads
		for _, below := range top.folders {
			below.above = top
		}
	}
	top.info, _ = os.Lstat(p.root)
	p.top = top
}

// rulesFor reads a folder's rules afresh.
func (p *project) rulesFor(f *folder) *ignoring.Rules {
	if f.above != nil {
		return walking.RulesBelow(f.above.rules, filepath.Base(f.path))
	}
	rules := p.rules
	if _, isInOne := repositories.Holding(p.root); isInOne {
		// Git knows nothing of projects, and ignores one in an ignored folder.
		rules = &ignoring.Finder{User: p.user, Projects: func() []string { return nil }}
	}
	return rules.For(p.root)
}

// folderAt is the folder at a path, if it's one that's compared.
func (p *project) folderAt(path string) *folder {
	if path == p.root {
		return p.top
	}
	if p.top == nil || !watching.IsWithin(p.root, path) {
		return nil
	}
	found := p.top
	for name := range strings.SplitSeq(strings.TrimPrefix(path[len(p.root):], "/"), "/") {
		if found = found.folders[name]; found == nil {
			return nil
		}
	}
	return found
}

// walk reads folders, and those below them that need it, and adds them all to read.
func (p *project) walk(first []reading, read map[*folder]bool) {
	var mu sync.Mutex
	walked := map[*folder]bool{}
	walking.Spread(p.ctx, first, func(next reading) []reading {
		more := p.read(p.ctx, next)
		mu.Lock()
		defer mu.Unlock()
		walked[next.folder] = next.isWhole
		return more
	})
	mu.Lock()
	defer mu.Unlock()
	maps.Copy(read, walked)
}

// findIgnored goes by the folders that were just read, and by which of the ones from before are left.
func (p *project) findIgnored(read map[*folder]bool) {
	for known := range p.ignored {
		if p.folderAt(known.path) != known {
			delete(p.ignored, known)
		}
	}
	for folder := range read {
		if folder.tracked != nil && folder.rules.IgnoresEverything() {
			p.ignored[folder] = true
		} else {
			delete(p.ignored, folder)
		}
	}
}

// sumUp works out the marks of the folders that were read, and of those above them.
func (p *project) sumUp(read map[*folder]bool) {
	all, isSummed := map[*folder]bool{}, map[*folder]bool{}
	for next := range read {
		for _, below := range next.folders {
			if below.isTop {
				// What the folder above has of a submodule counts too.
				all[below] = true
			}
		}
		for ; next != nil && !isSummed[next]; next = next.above {
			all[next], isSummed[next] = true, true
		}
	}
	// The deepest come first, and a path is longer than that of any folder above.
	for _, next := range slices.SortedFunc(maps.Keys(all), func(a, b *folder) int { return len(b.path) - len(a.path) }) {
		next.sum()
	}
}

// enter finds out which repository a folder's files are in.
func (p *project) enter(f *folder) {
	f.isTop, f.holding, f.repository, f.tracked = false, nil, nil, nil
	if f.above == nil {
		if found, isInOne := repositories.Holding(p.root); isInOne {
			f.isTop = found.Top == p.root
			f.use(p.repositoryOf(found))
			return
		}
	} else if found, isOne := repositories.At(f.path); isOne {
		f.isTop = true
		f.use(p.repositoryOf(found))
		return
	}
	if _, err := os.Lstat(filepath.Join(f.path, ".git")); err == nil {
		p.awaitRepository(f.path)
	}
	if f.above != nil {
		f.holding, f.repository, f.tracked = f.above.holding, f.above.repository, f.above.tracked.below(f.name)
	}
}

func (f *folder) use(r *repository) {
	f.holding = r
	if r.isReadable {
		f.repository, f.tracked = r, r.tracked.at(r.relative(f.path))
	}
}

func (p *project) repositoryOf(found repositories.Repository) *repository {
	p.finding.Lock()
	defer p.finding.Unlock()
	known := p.repositories[found.Top]
	if known != nil && known.isStill(found) {
		return known
	}
	if known != nil {
		known.stopListening()
	}
	known = newRepository(found, p.user, p.log)
	p.repositories[found.Top] = known
	return known
}

// awaitRepository waits for Git to finish making one, since its folder is there first.
func (p *project) awaitRepository(top string) {
	p.finding.Lock()
	defer p.finding.Unlock()
	if p.unfinished[top] != nil || p.ctx.Err() != nil {
		return
	}
	stop, err := p.watcher.Folder(filepath.Join(top, ".git"), func(watching.FolderEvent) {
		p.hear(watching.TreeChange{Event: watching.InFolder, Folder: top})
	})
	if err != nil {
		// It's a file, which leads to nothing.
		return
	}
	p.unfinished[top] = stop
	if _, isOne := repositories.At(top); isOne {
		// It was finished before it was watched.
		p.hear(watching.TreeChange{Event: watching.InFolder, Folder: top})
	}
}

// loadRepositories reads what Git has now, and adds the folders where that makes a difference.
func (p *project) loadRepositories(changed changes) {
	for top, known := range p.repositories {
		own := p.folderAt(top)
		if watching.IsWithin(top, p.root) {
			own = p.top
		}
		if own == nil || own.holding != known {
			continue
		}
		if !known.isStill(known.Repository) {
			changed.add(own.path, true)
			continue
		}
		// A new branch can be in other folders. They're followed before it's read, so a commit made
		// meanwhile isn't missed.
		known.listen(p.watcher, p.hearOfGit)
		hasChanged, isSetUpAnew := known.loadAgain()
		if !hasChanged {
			continue
		}
		if isSetUpAnew || own.repository == nil || !known.isReadable {
			changed.add(own.path, true)
			continue
		}
		changed.add(own.path, false)
		own.retrack(known.tracked.at(known.relative(own.path)), changed)
	}
}

// retrack gives a folder what Git has of it now, and adds those where it's something else.
func (f *folder) retrack(now *tracked, changed changes) {
	before := f.tracked
	f.tracked = now
	if !before.isSame(now) || before.hasGone(f) || now.hasGone(f) {
		changed.add(f.path, false)
	}
	for _, below := range f.folders {
		if !below.isTop {
			below.retrack(now.below(below.name), changed)
		}
	}
}

// hasGone reports whether Git has a folder that isn't there, or that wasn't when it was last read.
func (t *tracked) hasGone(f *folder) bool {
	if t == nil {
		return false
	}
	for name := range t.folders {
		if below := f.folders[name]; below == nil {
			return true
		}
	}
	return false
}

// dropRepositories forgets those whose folders are gone.
func (p *project) dropRepositories() {
	p.finding.Lock()
	defer p.finding.Unlock()
	for top, known := range p.repositories {
		found := p.folderAt(top)
		if watching.IsWithin(top, p.root) {
			found = p.top
		}
		if found == nil || found.holding != known {
			known.stopListening()
			delete(p.repositories, top)
		}
	}
	for top, stop := range p.unfinished {
		found := p.folderAt(top)
		_, err := os.Lstat(filepath.Join(top, ".git"))
		if found == nil || found.isTop || err != nil {
			stop()
			delete(p.unfinished, top)
		}
	}
}

// listen follows the repositories that are new.
func (p *project) listen() {
	p.finding.Lock()
	defer p.finding.Unlock()
	for _, known := range p.repositories {
		if known.watch == nil {
			known.listen(p.watcher, p.hearOfGit)
			// It can have changed between being read and being followed.
			p.hearOfGit()
		}
	}
}
