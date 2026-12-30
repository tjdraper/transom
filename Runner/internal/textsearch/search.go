// Package textsearch finds text in a project's files, with unsaved edits in place of what's on disk.
package textsearch

import (
	"context"
	"path/filepath"
	"slices"
	"strings"
	"sync/atomic"
	"time"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/documents"
	"github.com/tjdraper/transom/Runner/internal/ignoring"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/walking"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

const (
	matchesAtMost = 10_000

	// gathers is how long results are gathered into one message, after the first ones.
	gathers = 30 * time.Millisecond

	// messageAtMost is about how large one message of results gets.
	messageAtMost = 512 << 10

	// filesTogether is how many files are one piece of work.
	filesTogether = 8
)

// Searcher answers search/text.
type Searcher struct {
	Access    *access.Access
	Rules     *ignoring.Finder
	Documents *documents.Store
}

// search is one search.
type search struct {
	*Searcher
	reader

	root        string
	selection   selection
	withIgnored bool
	replacement *replacement
	limit       int
	// edited are the paths of files whose unsaved edits are searched instead.
	edited map[string]bool

	results chan result
	// isEnough is set once nothing more is wanted.
	isEnough atomic.Bool
}

type result struct {
	file  protocol.FoundText
	found found
}

// Search looks for text in the project at root. It gives tell the matches as it finds them, from its own
// goroutine, and never after it has returned.
func (s *Searcher) Search(
	ctx context.Context, root string, asked protocol.SearchText, tell func([]protocol.FoundText),
) (protocol.SearchTextResult, *protocol.Error) {
	var none protocol.SearchTextResult
	if asked.Query == "" || asked.Limit <= 0 {
		return none, protocol.InvalidParams()
	}
	pattern, refusal := patternOf(asked)
	if refusal != nil {
		return none, refusal
	}
	if refusal := s.Access.Enter(ctx, root); refusal != nil {
		return none, refusal
	}
	isInside := func(path string) bool { return watching.IsWithin(root, path) }
	one := &search{
		Searcher: s, reader: reader{pattern: pattern, encodings: s.Documents.Encodings(isInside)},
		root: root, selection: selectionOf(asked.Include, asked.Exclude), withIgnored: asked.IncludeIgnored,
		limit: min(asked.Limit, matchesAtMost), edited: map[string]bool{}, results: make(chan result, 64),
	}
	if asked.Replacement != nil {
		replacement := replacementOf(*asked.Replacement, pattern, asked.Regex)
		one.replacement = &replacement
	}
	return one.run(ctx, s.Documents.Edited(isInside), tell)
}

func (s *search) run(ctx context.Context, edited []documents.Edited, tell func([]protocol.FoundText)) (protocol.SearchTextResult, *protocol.Error) {
	working, stop := context.WithCancel(ctx)
	defer stop()
	// The files somebody is working on come first.
	pieces := []piece{{folder: "", rules: s.Rules.For(s.root), isIn: s.selection.start()}}
	for _, one := range edited {
		s.edited[one.Path] = true
		if one.Text.Size() <= searchedAtMost && s.takesEdited(one.Path) {
			pieces = append(pieces, piece{edited: &one})
		}
	}
	done := make(chan struct{})
	go func() {
		defer close(done)
		walking.Spread(working, pieces, func(p piece) []piece { return s.work(working, p) })
	}()
	total := s.gather(working, done, tell)
	if ctx.Err() != nil {
		return protocol.SearchTextResult{}, protocol.Cancelled()
	}
	return total, nil
}

func (s *search) takesEdited(path string) bool {
	relative := strings.TrimPrefix(path[len(s.root):], "/")
	if slices.Contains(strings.Split(relative, "/"), ".git") || !s.selection.takesFile(relative) {
		return false
	}
	folder, name := filepath.Split(path)
	return s.withIgnored || !s.Rules.For(folder).Ignores(name, false)
}

// piece is some of the work: a folder to list, some files in one, or a document. Folders are relative to
// the project, and end with a slash unless they're its own.
type piece struct {
	folder string
	files  []string
	rules  *ignoring.Rules
	// isIn is whether the folder is one to include, so its files are unless a pattern says otherwise.
	isIn   bool
	edited *documents.Edited
}

func (s *search) work(ctx context.Context, p piece) []piece {
	switch {
	case s.isEnough.Load():
		return nil
	case p.edited != nil:
		if found := s.look([]byte(p.edited.Text.String()), s.limit); len(found.matches) > 0 {
			s.give(ctx, result{found: found, file: protocol.FoundText{
				Path: p.edited.Path, DocumentID: p.edited.DocumentID, Version: p.edited.Version,
			}})
		}
		return nil
	case p.files != nil:
		for _, name := range p.files {
			if ctx.Err() != nil || s.isEnough.Load() {
				return nil
			}
			s.searchFile(ctx, filepath.Join(s.root, p.folder, name))
		}
		return nil
	default:
		return s.list(ctx, p)
	}
}

func (s *search) searchFile(ctx context.Context, path string) {
	revision := ""
	found, ok := s.search(ctx, path, func(c contents) found {
		revision = c.revision
		return s.look(c.text, s.limit)
	})
	if ok {
		s.give(ctx, result{found: found, file: protocol.FoundText{Path: path, Revision: revision}})
	}
}

func (s *search) give(ctx context.Context, r result) {
	r.file.Matches = r.found.matches
	select {
	case s.results <- r:
	case <-ctx.Done():
	}
}

// list gives a folder's files and folders as more work. The files are last, since those are done first.
func (s *search) list(ctx context.Context, p piece) []piece {
	folder := filepath.Join(s.root, p.folder)
	listed, err := walking.Read(ctx, s.Access, folder, p.rules)
	if err != nil {
		return nil
	}
	var more []piece
	for _, item := range listed.Folders {
		path := p.folder + item.Name
		if (item.IsIgnored && !s.withIgnored) || s.selection.leavesOut(path, true) {
			continue
		}
		more = append(more, piece{
			folder: path + "/", rules: walking.RulesBelow(p.rules, item.Name), isIn: s.selection.takesIn(path, true, p.isIn),
		})
	}
	var names []string
	for _, item := range listed.Files {
		path := p.folder + item.Name
		// What a link leads to is found where it is, or is outside the project.
		if item.IsLink || (item.IsIgnored && !s.withIgnored) || s.selection.leavesOut(path, false) ||
			!s.selection.takesIn(path, false, p.isIn) || s.edited[filepath.Join(folder, item.Name)] {
			continue
		}
		names = append(names, item.Name)
	}
	for some := range slices.Chunk(names, filesTogether) {
		more = append(more, piece{folder: p.folder, files: some})
	}
	return more
}

// gather passes results on until the work is done or there are enough.
func (s *search) gather(ctx context.Context, done <-chan struct{}, tell func([]protocol.FoundText)) protocol.SearchTextResult {
	var total protocol.SearchTextResult
	b := batch{tell: func(files []protocol.FoundText) {
		// When results are waiting too, select can choose them over the cancellation.
		if ctx.Err() == nil {
			tell(files)
		}
	}}
	defer b.send()
	replaced := 0
	take := func(r result) (isEnough bool) {
		left := s.limit - total.Matches
		if replaced += r.found.replaced; left == 0 || replaced > replacementsAtMost {
			total.Limited = true
			return true
		}
		if len(r.file.Matches) > left {
			r.file.Matches, r.found.isCut = r.file.Matches[:left], true
		}
		total.Files++
		total.Matches += len(r.file.Matches)
		total.Limited = r.found.isCut
		b.add(r.file)
		return total.Limited
	}
	for {
		select {
		case r := <-s.results:
			if take(r) {
				s.isEnough.Store(true)
				return total
			}
		case <-b.due:
			b.send()
		case <-ctx.Done():
			return total
		case <-done:
			for {
				select {
				case r := <-s.results:
					if take(r) {
						return total
					}
				default:
					return total
				}
			}
		}
	}
}

// batch sends the first results at once, and gathers the ones after them.
type batch struct {
	tell   func([]protocol.FoundText)
	files  []protocol.FoundText
	size   int
	sentAt time.Time
	due    <-chan time.Time
}

func (b *batch) add(file protocol.FoundText) {
	// A file with very many is sent in parts.
	part := protocol.FoundText{Path: file.Path, Revision: file.Revision, DocumentID: file.DocumentID, Version: file.Version}
	for _, match := range file.Matches {
		part.Matches = append(part.Matches, match)
		b.size += sizeOf(match)
		if b.size >= messageAtMost {
			b.files = append(b.files, part)
			b.send()
			part.Matches = nil
		}
	}
	if len(part.Matches) > 0 {
		b.files = append(b.files, part)
	}
	switch since := time.Since(b.sentAt); {
	case since >= gathers:
		b.send()
	case b.due == nil:
		b.due = time.After(gathers - since)
	}
}

func sizeOf(match protocol.TextMatch) int {
	const numbers = 100
	size := numbers + len(match.Text)
	if match.Replacement != nil {
		size += len(*match.Replacement)
	}
	return size
}

func (b *batch) send() {
	b.due = nil
	if len(b.files) == 0 {
		return
	}
	b.tell(b.files)
	b.files, b.size, b.sentAt = nil, 0, time.Now()
}
