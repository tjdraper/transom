package finding

import (
	"context"
	"fmt"
	"log/slog"
	"math/rand/v2"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/ignoring"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/repositories"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

func must(t *testing.T, err error) {
	t.Helper()
	if err != nil {
		t.Fatal(err)
	}
}

type project struct {
	t      *testing.T
	folder string
	finder *Finder
}

func projectWith(t *testing.T, files ...string) *project {
	t.Helper()
	folder, err := filepath.EvalSymlinks(t.TempDir())
	must(t, err)
	reached := access.New(t.TempDir())
	rules := &ignoring.Finder{User: repositories.NewUser(reached), Projects: func() []string { return []string{folder} }}
	p := &project{t: t, folder: folder, finder: New(reached, rules, slog.New(slog.DiscardHandler))}
	for _, file := range files {
		p.write(file, "")
	}
	return p
}

func (p *project) write(path, text string) {
	p.t.Helper()
	path = filepath.Join(p.folder, path)
	must(p.t, os.MkdirAll(filepath.Dir(path), 0o700))
	must(p.t, os.WriteFile(path, []byte(text), 0o600))
}

func (p *project) find(query string, withIgnored bool) []string {
	p.t.Helper()
	result, refusal := p.finder.Find(p.t.Context(), p.folder, protocol.SearchFiles{Query: query, Limit: 1000, IncludeIgnored: withIgnored}, nil)
	if refusal != nil {
		p.t.Fatal(refusal)
	}
	var found []string
	for _, file := range result.Files {
		found = append(found, strings.TrimPrefix(file.Path, p.folder+"/"))
	}
	slices.Sort(found)
	return found
}

func (p *project) expect(what string, got []string, want ...string) {
	p.t.Helper()
	if !slices.Equal(got, want) {
		p.t.Errorf("%s: got %q, want %q", what, got, want)
	}
}

func TestIgnoredFilesAreFoundOnlyWhenIncluded(t *testing.T) {
	// Arrange
	p := projectWith(t, "a.php", "vendor/deep/a.php", "a.log", ".git/a.php", "src/.git", "src/a.php")
	p.write(".gitignore", "vendor/\n*.log\n")
	_, done := p.finder.Open(p.folder)
	defer done()

	// Act and assert
	p.expect("without", p.find("a.", false), "a.php", "src/a.php")
	p.expect("with", p.find("a.", true), "a.log", "a.php", "src/a.php", "vendor/deep/a.php")
	p.expect("without again", p.find("a.", false), "a.php", "src/a.php")
}

func TestLinksAreFoundWhenTheyLeadToFiles(t *testing.T) {
	// Arrange
	p := projectWith(t, "real/notes.md")
	must(t, os.Symlink(filepath.Join(p.folder, "real/notes.md"), filepath.Join(p.folder, "linked-notes.md")))
	must(t, os.Symlink(filepath.Join(p.folder, "gone-notes.md"), filepath.Join(p.folder, "broken-notes.md")))
	must(t, os.Symlink(p.folder, filepath.Join(p.folder, "loop-notes.md")))

	// Act
	found := p.find("notes", false)

	// Assert
	p.expect("found", found, "linked-notes.md", "real/notes.md")
}

// TestNamesStayRight makes changes of every kind, and compares with a project that's read afresh.
func TestNamesStayRight(t *testing.T) {
	// Arrange
	p := projectWith(t, "f1.php", "a/f2.php", "a/b/f3.php", "vendor/x/f4.php")
	p.write(".gitignore", "vendor\n")
	hear, done := p.finder.Open(p.folder)
	defer done()
	p.find("f", true)
	random := rand.New(rand.NewPCG(5, 6)) //nolint:gosec // G404: the same changes each time.
	folders := []string{"", "a", "a/b", "c", "c/d", "vendor", "vendor/x"}
	heard := func(event watching.TreeEvent, path string) {
		hear(watching.TreeChange{Event: event, Folder: filepath.Join(p.folder, path)})
	}
	for step := range 300 {
		in := folders[random.IntN(len(folders))]
		name := filepath.Join(in, fmt.Sprintf("f%d.php", random.IntN(6)))
		what := ""

		// Act
		switch random.IntN(5) {
		case 0, 1:
			what = "made " + name
			isNew := !exists(filepath.Join(p.folder, in))
			p.write(name, "")
			if isNew {
				// A new folder is heard of in the one above it, and then by itself.
				heard(watching.InFolder, filepath.Dir(in))
				heard(watching.InFolder, "")
			}
		case 2:
			what = "deleted " + name
			_ = os.Remove(filepath.Join(p.folder, name))
		case 3:
			if in == "" {
				continue
			}
			what = "deleted the folder " + in
			must(t, os.RemoveAll(filepath.Join(p.folder, in)))
			heard(watching.InFolder, filepath.Dir(in))
		case 4:
			rules := []string{"vendor\n", "vendor\na/b\n", "vendor\nf1.php\n", "c\n"}[random.IntN(4)]
			what = "ignored " + rules
			p.write(".gitignore", rules)
			heard(watching.RulesChanged, "")
			in = ""
		}
		heard(watching.InFolder, in)
		if in != "" {
			heard(watching.InFolder, filepath.Dir(in))
		}

		// Assert
		for _, withIgnored := range []bool{false, true} {
			got := p.find("f", withIgnored)
			fresh := &project{t: t, folder: p.folder, finder: New(p.finder.access, p.finder.rules, p.finder.log)}
			if want := fresh.find("f", withIgnored); !slices.Equal(got, want) {
				t.Fatalf("step %d, %s, ignored %v:\ngot  %q\nwant %q", step, what, withIgnored, got, want)
			}
		}
	}
}

func exists(path string) bool {
	_, err := os.Lstat(path)
	return err == nil
}

func TestWhatNobodyHeardOfIsNoticedByTheNextSearches(t *testing.T) {
	// Arrange
	p := projectWith(t, "a.php", "vendor/a.php")
	p.write(".gitignore", "vendor\n")
	_, done := p.finder.Open(p.folder)
	defer done()
	p.find("new", true)
	p.write("vendor/new.php", "")
	index, _ := p.finder.indexOf(p.folder)
	index.mu.Lock()
	index.checkedAt = time.Time{}
	index.mu.Unlock()

	// Act
	var found []string
	for giveUp := time.Now().Add(5 * time.Second); len(found) == 0 && time.Now().Before(giveUp); {
		found = p.find("new", true)
	}

	// Assert
	p.expect("found", found, "vendor/new.php")
}

func TestIgnoredNamesAreForgottenAndReadAgain(t *testing.T) {
	// Arrange
	p := projectWith(t, "a.php", "vendor/a.php")
	p.write(".gitignore", "vendor\n")
	_, done := p.finder.Open(p.folder)
	defer done()
	p.find("a", true)
	index, _ := p.finder.indexOf(p.folder)
	index.mu.Lock()
	index.usedAt = time.Time{}
	index.mu.Unlock()

	// Act
	index.forgetIgnored()

	// Assert
	index.mu.Lock()
	left := len(index.ignored)
	index.mu.Unlock()
	if left != 0 {
		t.Errorf("%d folders are still kept", left)
	}
	p.expect("found again", p.find("a.", true), "a.php", "vendor/a.php")
}

func TestReadingIgnoredFilesGoesOnAfterASearchIsCancelled(t *testing.T) {
	// Arrange
	p := projectWith(t, "a.php")
	_, done := p.finder.Open(p.folder)
	defer done()
	ctx, cancel := context.WithCancel(t.Context())
	cancel()

	// Act
	_, refusal := p.finder.Find(ctx, p.folder, protocol.SearchFiles{Query: "a", Limit: 10}, nil)

	// Assert
	if refusal == nil || refusal.Code != protocol.CodeCancelled {
		t.Errorf("got %v", refusal)
	}
	p.expect("found", p.find("a.", false), "a.php")
}

func TestRecentFilesComeFirst(t *testing.T) {
	// Arrange
	p := projectWith(t, "a/Cart.php", "b/Cart.php", "c/Cart.php", "vendor/x.php")
	recent := []string{filepath.Join(p.folder, "gone.php"), filepath.Join(p.folder, "c/Cart.php"), filepath.Join(p.folder, "b/Cart.php")}
	ask := func(query string) string {
		result, refusal := p.finder.Find(t.Context(), p.folder, protocol.SearchFiles{Query: query, Limit: 10}, recent)
		if refusal != nil {
			t.Fatal(refusal)
		}
		var found []string
		for _, file := range result.Files {
			found = append(found, strings.TrimPrefix(file.Path, p.folder+"/"))
		}
		return strings.Join(found, " ")
	}

	// Act
	named, empty := ask("cart"), ask(" ")

	// Assert
	if named != "c/Cart.php b/Cart.php a/Cart.php" {
		t.Errorf("by name: %s", named)
	}
	if empty != "c/Cart.php b/Cart.php" {
		t.Errorf("with nothing typed: %s", empty)
	}
}

func TestAProjectThatIsGoneOrABadLimitIsRefused(t *testing.T) {
	// Arrange
	p := projectWith(t)

	// Act
	_, gone := p.finder.Find(t.Context(), filepath.Join(p.folder, "gone"), protocol.SearchFiles{Query: "a", Limit: 1}, nil)
	_, noLimit := p.finder.Find(t.Context(), p.folder, protocol.SearchFiles{Query: "a"}, nil)

	// Assert
	if gone == nil || gone.Code != protocol.CodeNotFound {
		t.Errorf("a missing project got %v", gone)
	}
	if noLimit == nil || noLimit.Code != protocol.CodeInvalidParams {
		t.Errorf("no limit got %v", noLimit)
	}
}
