// Package finding finds a project's files by their names.
package finding

import (
	"cmp"
	"context"
	"log/slog"
	"os"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
	"sync"
	"sync/atomic"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/ignoring"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

const (
	filesAtMost = 1000
	// queryAtMost is longer than any path that could be meant.
	queryAtMost = 4096

	// forName is for a match in the name alone, and the others for all of the name, with its extension
	// or without.
	forName      = 20
	forWholeName = 40
	forWholeStem = 30

	// forRecent is for the file opened last. Each one before it gets a little less.
	forRecent = 30
)

// Finder finds files by name. It keeps the names of projects that are open.
type Finder struct {
	access *access.Access
	rules  *ignoring.Finder
	log    *slog.Logger

	mu   sync.Mutex
	open map[string]*opened
}

type opened struct {
	index *index
	count int
}

// New makes one.
func New(reached *access.Access, rules *ignoring.Finder, log *slog.Logger) *Finder {
	return &Finder{access: reached, rules: rules, log: log, open: map[string]*opened{}}
}

// Open keeps a project's names once they've been read, until close is called as often as this was. hear
// has to be told of what changes in the project.
func (f *Finder) Open(root string) (hear func(watching.TreeChange), closeIt func()) {
	f.mu.Lock()
	defer f.mu.Unlock()
	project := f.open[root]
	if project == nil {
		project = &opened{index: newIndex(root, f.access, f.rules, f.log)}
		f.open[root] = project
	}
	project.count++
	return project.index.hear, sync.OnceFunc(func() {
		f.mu.Lock()
		defer f.mu.Unlock()
		project.count--
		if project.count == 0 {
			project.index.close()
			delete(f.open, root)
		}
	})
}

// Find answers search/files. recent are the files opened most recently, the last first.
func (f *Finder) Find(ctx context.Context, root string, asked protocol.SearchFiles, recent []string) (protocol.SearchFilesResult, *protocol.Error) {
	none := protocol.SearchFilesResult{Files: []protocol.FoundPath{}}
	if asked.Limit <= 0 || len(asked.Query) > queryAtMost {
		return none, protocol.InvalidParams()
	}
	if refusal := f.access.Enter(ctx, root); refusal != nil {
		return none, refusal
	}
	limit := min(asked.Limit, filesAtMost)
	index, done := f.indexOf(root)
	defer done()
	terms := termsOf(asked.Query)
	if len(terms) == 0 {
		// Someone is about to type a name.
		go func() { _, _ = index.current(index.ctx, asked.IncludeIgnored) }()
		return protocol.SearchFilesResult{Files: stillThere(recent, limit)}, nil
	}
	folders, refusal := index.current(ctx, asked.IncludeIgnored)
	if refusal != nil {
		return none, refusal
	}
	s := &search{root: root, terms: terms, limit: limit, withIgnored: asked.IncludeIgnored, recent: map[string]int{}}
	for _, term := range terms {
		s.letters |= term.letters
	}
	for i, path := range recent[:min(len(recent), forRecent)] {
		if relative, isInside := index.relative(path); isInside {
			s.recent[strings.TrimSuffix(relative, "/")] = forRecent - i
		}
	}
	s.mostAfter = make([]int, len(terms))
	most := 0
	if len(s.recent) > 0 {
		most = forRecent
	}
	for i := len(terms) - 1; i >= 0; i-- {
		s.mostAfter[i] = most
		most += terms[i].mostInPath() + forName + forWholeName
	}
	best := s.run(ctx, folders)
	if ctx.Err() != nil {
		return none, protocol.Cancelled()
	}
	result := none
	for _, found := range best {
		result.Files = append(result.Files, s.describe(found))
	}
	return result, nil
}

func (f *Finder) indexOf(root string) (found *index, done func()) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if project := f.open[root]; project != nil {
		return project.index, func() {}
	}
	once := newIndex(root, f.access, f.rules, f.log)
	return once, once.close
}

func stillThere(recent []string, limit int) []protocol.FoundPath {
	files := []protocol.FoundPath{}
	for _, path := range recent {
		if len(files) == limit {
			break
		}
		if info, err := os.Stat(path); err == nil && info.Mode().IsRegular() {
			files = append(files, protocol.FoundPath{Path: path, Matched: []protocol.ByteRange{}})
		}
	}
	return files
}

// search is one search by name.
type search struct {
	root        string
	terms       []term
	letters     letters
	limit       int
	withIgnored bool
	recent      map[string]int
	// mostAfter is the most that the terms after each one can add, with a recent file's share.
	mostAfter []int
	// worst is the last of the best, as far as any worker knows. It's nil until there are enough.
	worst atomic.Pointer[match]
	// isNamesOnly is whether the rest of the paths are left for later.
	isNamesOnly bool

	mu   sync.Mutex
	best []match
}

type match struct {
	folder string
	name   string
	score  int
}

// compare puts the better match first.
func compare(a, b match) int {
	return cmp.Or(
		cmp.Compare(b.score, a.score),
		cmp.Compare(len(a.folder)+len(a.name), len(b.folder)+len(b.name)),
		cmp.Compare(a.folder, b.folder),
		cmp.Compare(a.name, b.name),
	)
}

func (s *search) run(ctx context.Context, folders []*folder) []match {
	if len(s.terms) == 1 && !s.terms[0].isPath && len(folders) > together {
		// Names alone are quick to look through, and often leave no path with a chance.
		s.isNamesOnly = true
		s.pass(ctx, folders)
		s.isNamesOnly = false
		if worst := s.worst.Load(); worst != nil && s.terms[0].mostInPath()+s.mostAfter[0] < worst.score {
			return s.trimmed()
		}
		s.best = nil
	}
	s.pass(ctx, folders)
	return s.trimmed()
}

func (s *search) trimmed() []match {
	slices.SortFunc(s.best, compare)
	return s.best[:min(len(s.best), s.limit)]
}

// together is how many folders a worker takes at a time.
const together = 32

func (s *search) pass(ctx context.Context, folders []*folder) {
	var next atomic.Int64
	var workers sync.WaitGroup
	for range min(runtime.GOMAXPROCS(0), len(folders)/together+1) {
		workers.Go(func() {
			w := &worker{search: s}
			for ctx.Err() == nil {
				end := int(next.Add(together))
				start := end - together
				if start >= len(folders) {
					return
				}
				for _, one := range folders[start:min(end, len(folders))] {
					w.look(one)
				}
				w.share()
			}
		})
	}
	workers.Wait()
}

// share puts what a worker found with the rest, so all of them learn how good a match has to be.
func (w *worker) share() {
	if len(w.found) == 0 {
		return
	}
	w.mu.Lock()
	defer w.mu.Unlock()
	w.best = append(w.best, w.found...)
	w.found = w.found[:0]
	if len(w.best) >= 2*w.limit || (len(w.best) >= w.limit && w.worst.Load() == nil) {
		w.best = w.trimmed()
		w.worst.Store(new(w.best[w.limit-1]))
	}
}

// worker is what one goroutine of a search has found.
type worker struct {
	*search

	matcher matcher
	path    []byte
	found   []match
}

func (w *worker) look(in *folder) {
	w.lookAt(in, in.files)
	if w.withIgnored {
		w.lookAt(in, in.ignoredFiles)
	}
}

func (w *worker) lookAt(in *folder, files []file) {
	last := w.worst.Load()
	worst := 0
	if last != nil {
		worst = last.score
	}
	for i := range files {
		one := &files[i]
		if w.letters&^(in.letters|one.letters) != 0 {
			continue
		}
		w.path = append(append(w.path[:0], in.path...), one.name...)
		score, isMatch := w.scoreOf(w.path, len(in.path), one.letters, worst, nil)
		if !isMatch {
			continue
		}
		if len(w.recent) > 0 {
			score += w.recent[string(w.path)]
		}
		// The last of the best can be this one, from when only the names were looked at.
		if next := (match{folder: in.path, name: one.name, score: score}); last == nil || compare(next, *last) <= 0 {
			w.found = append(w.found, next)
		}
	}
}

// scoreOf adds up the terms, all of which have to match. name is where the file's name starts in path. It
// gives up on a file that can't get as much as worst, before it looks through all of a long path.
func (w *worker) scoreOf(path []byte, name int, inName letters, worst int, places *[]int) (score int, isMatch bool) {
	for i := range w.terms {
		one := &w.terms[i]
		best, isIn := 0, false
		isInName := false
		if !one.isPath && one.letters&^inName == 0 {
			if best, isIn = w.matcher.score(one, path[name:], nil); isIn {
				isInName = true
				best += forName + wholeness(one.text, path[name:])
			}
		}
		// One that's all together in the name can't do better.
		if !isIn || best < len(one.text)*(forLetter+forFollowing) {
			if w.isNamesOnly {
				return best + score, isIn
			}
			// Letters that aren't all together score less, which a quick look tells.
			most := one.mostInPath()
			if spare := worst - score - w.mostAfter[i]; max(best, most) < spare ||
				(max(best, most-gapCosts) < spare && !isTogether(one, path)) {
				return 0, false
			}
			if inPath, isInPath := w.matcher.score(one, path, nil); isInPath && (!isIn || inPath > best) {
				best, isIn, isInName = inPath, true, false
			}
		}
		if !isIn {
			return 0, false
		}
		score += best
		if places == nil {
			continue
		}
		from := 0
		if isInName {
			from = name
		}
		var found []int
		w.matcher.score(one, path[from:], &found)
		for _, at := range found {
			*places = append(*places, from+at)
		}
	}
	return score, true
}

func wholeness(term string, name []byte) int {
	switch {
	case len(term) == len(name):
		return forWholeName
	case len(term) < len(name) && name[len(term)] == '.' && strings.EqualFold(term, string(name[:len(term)])):
		return forWholeStem
	default:
		return 0
	}
}

// describe says which parts of the whole path matched.
func (s *search) describe(found match) protocol.FoundPath {
	relative := found.folder + found.name
	w := &worker{search: s}
	var places []int
	w.scoreOf([]byte(relative), len(found.folder), lettersOf(found.name), 0, &places)
	slices.Sort(places)
	path := filepath.Join(s.root, relative)
	described := protocol.FoundPath{Path: path, Matched: []protocol.ByteRange{}}
	from := len(path) - len(relative)
	for _, at := range slices.Compact(places) {
		start := protocol.ByteOffset(from + at)
		end := start + 1
		for int(end) < len(path) && path[end]&0xC0 == 0x80 {
			end++
		}
		if last := len(described.Matched) - 1; last >= 0 && described.Matched[last].End == start {
			described.Matched[last].End = end
		} else {
			described.Matched = append(described.Matched, protocol.ByteRange{Start: start, End: end})
		}
	}
	return described
}
