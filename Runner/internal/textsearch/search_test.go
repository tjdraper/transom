package textsearch

import (
	"context"
	"fmt"
	"log/slog"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/documents"
	"github.com/tjdraper/transom/Runner/internal/ignoring"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/repositories"
	"github.com/tjdraper/transom/Runner/internal/rope"
	"github.com/tjdraper/transom/Runner/internal/textencoding"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

func must(t *testing.T, err error) {
	t.Helper()
	if err != nil {
		t.Fatal(err)
	}
}

type project struct {
	t        *testing.T
	folder   string
	searcher *Searcher
}

func projectWith(t *testing.T, files map[string]string) *project {
	t.Helper()
	folder, err := filepath.EvalSymlinks(t.TempDir())
	must(t, err)
	reached := access.New(t.TempDir())
	rules := &ignoring.Finder{User: repositories.NewUser(reached), Projects: func() []string { return []string{folder} }}
	open, err := documents.Load(documents.Options{
		DataFolder: t.TempDir(), Access: reached, Watcher: watching.New(), Log: slog.New(slog.DiscardHandler), Name: "Desk",
	})
	must(t, err)
	t.Cleanup(func() { _ = open.Close() })
	p := &project{t: t, folder: folder, searcher: &Searcher{Access: reached, Rules: rules, Documents: open}}
	for path, text := range files {
		path = filepath.Join(folder, path)
		must(t, os.MkdirAll(filepath.Dir(path), 0o700))
		must(t, os.WriteFile(path, []byte(text), 0o600))
	}
	return p
}

func (p *project) search(asked protocol.SearchText) (map[string]protocol.FoundText, protocol.SearchTextResult) {
	p.t.Helper()
	if asked.Limit == 0 {
		asked.Limit = 1000
	}
	found := map[string]protocol.FoundText{}
	result, refusal := p.searcher.Search(p.t.Context(), p.folder, asked, func(files []protocol.FoundText) {
		for _, file := range files {
			path := strings.TrimPrefix(file.Path, p.folder+"/")
			file.Matches = append(found[path].Matches, file.Matches...)
			found[path] = file
		}
	})
	if refusal != nil {
		p.t.Fatal(refusal)
	}
	return found, result
}

func pathsOf(found map[string]protocol.FoundText) string {
	paths := make([]string, 0, len(found))
	for path := range found {
		paths = append(paths, path)
	}
	slices.Sort(paths)
	return strings.Join(paths, " ")
}

func TestWhichFilesAreSearched(t *testing.T) {
	// Arrange
	p := projectWith(t, map[string]string{
		"a.php": "x", "src/b.php": "x", "src/deep/c.php": "x", "src/bTest.php": "x", "notes.md": "x", ".env": "x", "empty.md": "",
		"vendor/d.php": "x", "a.log": "x", ".git/config": "x", ".gitignore": "vendor/\n*.log\n",
		"image.png": "\x89PNG\x00x", "late.bin": strings.Repeat("x", beginning+10) + "\x00",
	})
	must(t, os.Symlink(filepath.Join(p.folder, "a.php"), filepath.Join(p.folder, "link.php")))
	must(t, os.Symlink(p.folder, filepath.Join(p.folder, "loop")))
	tests := map[string]struct {
		include, exclude []string
		withIgnored      bool
		want             string
	}{
		"all but the ignored": {want: ".env a.php notes.md src/b.php src/bTest.php src/deep/c.php"},
		"the ignored too": {
			withIgnored: true, want: ".env a.log a.php notes.md src/b.php src/bTest.php src/deep/c.php vendor/d.php",
		},
		"one kind":              {include: []string{"*.md"}, want: "notes.md"},
		"one folder":            {include: []string{"src/"}, want: "src/b.php src/bTest.php src/deep/c.php"},
		"one from the top":      {include: []string{"/*.php"}, want: "a.php"},
		"a folder, but for one": {include: []string{"src", "!deep"}, want: "src/b.php src/bTest.php"},
		"without a folder":      {include: []string{"*.php"}, exclude: []string{"src/"}, want: "a.php"},
		"without some, but one": {exclude: []string{"*.php", "!b.php"}, want: ".env notes.md src/b.php"},
		"both":                  {include: []string{"src/**/*.php"}, exclude: []string{"*Test.php"}, want: "src/b.php src/deep/c.php"},
		"patterns of nothing":   {include: []string{"", "/"}, exclude: []string{"!"}, want: ".env a.php notes.md src/b.php src/bTest.php src/deep/c.php"},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			// Act
			found, result := p.search(protocol.SearchText{
				Query: "x", Include: test.include, Exclude: test.exclude, IncludeIgnored: test.withIgnored,
			})

			// Assert
			if got := pathsOf(found); got != test.want {
				t.Errorf("got %s, want %s", got, test.want)
			}
			if result.Files != len(found) || result.Matches != len(found) || result.Limited {
				t.Errorf("the answer was %+v for %d files", result, len(found))
			}
		})
	}
}

func TestPlacesCountInTheTextADocumentWouldHave(t *testing.T) {
	text := "caf\u00e9 total\r\n"
	for _, encoding := range []string{textencoding.UTF8, textencoding.UTF8WithBOM, textencoding.UTF16LE, textencoding.UTF16BE, textencoding.Latin1} {
		for _, query := range []string{"total", "TOTAL", "\u00e9 total"} {
			t.Run(encoding+" "+query, func(t *testing.T) {
				// Arrange
				data, _, _ := textencoding.Encode(rope.New(text), encoding)
				p := projectWith(t, map[string]string{"a.txt": data.String()})

				// Act
				found, _ := p.search(protocol.SearchText{Query: query})

				// Assert
				matches := found["a.txt"].Matches
				if len(matches) != 1 || !strings.EqualFold(text[matches[0].Start:matches[0].End], query) || matches[0].Text != "caf\u00e9 total" {
					t.Errorf("got %+v", matches)
				}
				if isMarked := strings.HasSuffix(found["a.txt"].Revision, "."+encoding); isMarked == (encoding == textencoding.UTF8) {
					t.Errorf("the revision is %s", found["a.txt"].Revision)
				}
			})
		}
	}
}

func TestASearchStopsAtItsLimit(t *testing.T) {
	// Arrange
	files := map[string]string{}
	for i := range 50 {
		files[fmt.Sprintf("%d.txt", i)] = strings.Repeat("x\n", 10)
	}
	p := projectWith(t, files)
	long := strings.Repeat("y", replacementsAtMost/100)
	tests := map[string]struct {
		asked     protocol.SearchText
		matches   int
		isLimited bool
	}{
		"fewer than there are": {protocol.SearchText{Limit: 105}, 105, true},
		"as many as there are": {protocol.SearchText{Limit: 500}, 500, false},
		"one less":             {protocol.SearchText{Limit: 499}, 499, true},
		"too much to replace":  {protocol.SearchText{Limit: 500, Replacement: &long}, 100, true},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			// Act
			test.asked.Query = "x"
			found, result := p.search(test.asked)

			// Assert
			count := 0
			for _, file := range found {
				count += len(file.Matches)
			}
			if count != test.matches || result != (protocol.SearchTextResult{Files: len(found), Matches: count, Limited: test.isLimited}) {
				t.Errorf("got %d matches in %d files, and %+v", count, len(found), result)
			}
		})
	}
}

func TestAFileWithVeryManyMatchesComesInParts(t *testing.T) {
	// Arrange
	p := projectWith(t, map[string]string{"a.txt": strings.Repeat("x"+strings.Repeat("<", 400)+"\n", matchesAtMost)})
	parts, count, last := 0, 0, protocol.ByteOffset(-1)

	// Act
	result, refusal := p.searcher.Search(t.Context(), p.folder, protocol.SearchText{Query: "x", Limit: matchesAtMost * 2}, func(files []protocol.FoundText) {
		parts++
		for _, match := range files[0].Matches {
			if match.Start <= last {
				t.Errorf("the match at %d came after the one at %d", match.Start, last)
			}
			last = match.Start
			count++
		}
	})

	// Assert
	if refusal != nil || parts < 2 || count != matchesAtMost || result.Files != 1 || result.Limited {
		t.Errorf("got %d matches in %d parts, %+v, and %v", count, parts, result, refusal)
	}
}

func TestACancelledSearchTellsNothingMore(t *testing.T) {
	// Arrange
	files := map[string]string{}
	for i := range 200 {
		files[fmt.Sprintf("%d.txt", i)] = "x"
	}
	p := projectWith(t, files)
	ctx, cancel := context.WithCancel(t.Context())
	told := 0

	// Act
	_, refusal := p.searcher.Search(ctx, p.folder, protocol.SearchText{Query: "x", Limit: 1000}, func([]protocol.FoundText) {
		told++
		cancel()
	})

	// Assert
	if refusal == nil || refusal.Code != protocol.CodeCancelled {
		t.Errorf("got %v", refusal)
	}
	if told != 1 {
		t.Errorf("it told of results %d times", told)
	}
}

func TestWhatCannotBeSearchedForIsRefused(t *testing.T) {
	// Arrange
	p := projectWith(t, nil)
	tests := map[string]struct {
		folder string
		asked  protocol.SearchText
		code   protocol.Code
	}{
		"nothing":            {p.folder, protocol.SearchText{Limit: 1}, protocol.CodeInvalidParams},
		"no limit":           {p.folder, protocol.SearchText{Query: "x"}, protocol.CodeInvalidParams},
		"a bad pattern":      {p.folder, protocol.SearchText{Query: "(", Regex: true, Limit: 1}, protocol.CodeBadPattern},
		"a folder that went": {p.folder + "/gone", protocol.SearchText{Query: "x", Limit: 1}, protocol.CodeNotFound},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			// Act
			_, refusal := p.searcher.Search(t.Context(), test.folder, test.asked, func([]protocol.FoundText) { t.Error("it found something") })

			// Assert
			if refusal == nil || refusal.Code != test.code {
				t.Errorf("got %v, want %v", refusal, test.code)
			}
		})
	}
}
