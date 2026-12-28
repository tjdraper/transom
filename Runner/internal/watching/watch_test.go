package watching

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/ignoring"
	"github.com/tjdraper/transom/Runner/internal/repositories"
)

// soon is the plan's limit on how long a change can take to reach a client.
const soon = 200 * time.Millisecond

func project(t *testing.T) string {
	t.Helper()
	top, err := filepath.EvalSymlinks(t.TempDir())
	must(t, err)
	must(t, os.MkdirAll(filepath.Join(top, "src/deep"), 0o700))
	must(t, os.MkdirAll(filepath.Join(top, "vendor/package"), 0o700))
	write(t, filepath.Join(top, ".gitignore"), "vendor\n")
	return top
}

func write(t *testing.T, path, text string) {
	t.Helper()
	must(t, os.WriteFile(path, []byte(text), 0o600))
}

func must(t *testing.T, err error) {
	t.Helper()
	if err != nil {
		t.Fatal(err)
	}
}

func finderFor(t *testing.T, root string) *ignoring.Finder {
	t.Helper()
	return &ignoring.Finder{User: repositories.NewUser(access.New(t.TempDir())), Projects: func() []string { return []string{root} }}
}

type heard struct {
	t       *testing.T
	changes chan TreeChange
	root    string
}

func watchTree(t *testing.T, watcher *Watcher, root string) heard {
	t.Helper()
	changes := make(chan TreeChange, 1<<16)
	stop, err := watcher.Tree(root, finderFor(t, root), func(change TreeChange) { changes <- change })
	must(t, err)
	t.Cleanup(stop)
	h := heard{t: t, changes: changes, root: root}
	h.settle()
	return h
}

// settle waits until the tree is being watched, and what the test's own setting up did has been
// heard. Linux watches the last folder last.
func (h heard) settle() {
	h.t.Helper()
	probe := filepath.Join(h.root, "zz-probe")
	must(h.t, os.MkdirAll(probe, 0o700))
	for i := range 100 {
		write(h.t, filepath.Join(probe, fmt.Sprint(i)), "")
		time.Sleep(50 * time.Millisecond)
		if slices.ContainsFunc(h.drain(), func(c TreeChange) bool { return c.Folder == probe }) {
			time.Sleep(3 * soon)
			h.drain()
			return
		}
	}
	h.t.Fatal("it never started")
}

func (h heard) drain() []TreeChange {
	var found []TreeChange
	for {
		select {
		case change := <-h.changes:
			found = append(found, change)
		default:
			return found
		}
	}
}

// expect waits for a change, and returns how long it took.
func (h heard) expect(event TreeEvent, folder string) time.Duration {
	h.t.Helper()
	started := time.Now()
	tooLong := time.After(5 * time.Second)
	var others []TreeChange
	for {
		select {
		case change := <-h.changes:
			if change.Event == event && change.Folder == folder {
				return time.Since(started)
			}
			others = append(others, change)
		case <-tooLong:
			h.t.Fatalf("never heard event %d in %s, only %v", event, folder, others)
		}
	}
}

func (h heard) expectNothingIn(folder string) {
	h.t.Helper()
	time.Sleep(2 * soon)
	for _, change := range h.drain() {
		if IsWithin(folder, change.Folder) {
			h.t.Errorf("heard %+v", change)
		}
	}
}

func TestAChangeIsHeardInTime(t *testing.T) {
	// Arrange
	top := project(t)
	tree := watchTree(t, New(), top)
	changes := map[string]func(){
		"a new file":     func() { write(t, filepath.Join(top, "src/deep/a"), "one") },
		"its text":       func() { write(t, filepath.Join(top, "src/deep/a"), "two") },
		"a rename":       func() { must(t, os.Rename(filepath.Join(top, "src/deep/a"), filepath.Join(top, "src/deep/b"))) },
		"a deleted file": func() { must(t, os.Remove(filepath.Join(top, "src/deep/b"))) },
	}
	for _, name := range []string{"a new file", "its text", "a rename", "a deleted file"} {
		// Act
		changes[name]()
		took := tree.expect(InFolder, filepath.Join(top, "src/deep"))

		// Assert
		t.Logf("%s took %v", name, took)
		if took > soon {
			t.Errorf("%s was heard only after %v", name, took)
		}
		time.Sleep(soon)
		tree.drain()
	}
}

func TestWhatIsIgnoredIsNotHeard(t *testing.T) {
	t.Parallel()
	// Arrange
	top := project(t)
	tree := watchTree(t, New(), top)

	// Act
	write(t, filepath.Join(top, "vendor/a"), "")
	write(t, filepath.Join(top, "vendor/package/a"), "")
	must(t, os.MkdirAll(filepath.Join(top, "src/vendor/new"), 0o700))
	write(t, filepath.Join(top, "src/vendor/new/a"), "")

	// Assert
	tree.expectNothingIn(filepath.Join(top, "vendor"))
	write(t, filepath.Join(top, "src/vendor/new/b"), "")
	tree.expectNothingIn(filepath.Join(top, "src/vendor"))
}

func TestNewFoldersAreFollowed(t *testing.T) {
	t.Parallel()
	// Arrange
	top := project(t)
	tree := watchTree(t, New(), top)

	// Act
	must(t, os.MkdirAll(filepath.Join(top, "new/deeper"), 0o700))
	time.Sleep(3 * soon)
	tree.drain()
	write(t, filepath.Join(top, "new/deeper/a"), "")
	tree.expect(InFolder, filepath.Join(top, "new/deeper"))
	must(t, os.Rename(filepath.Join(top, "new"), filepath.Join(top, "moved")))
	time.Sleep(3 * soon)
	tree.drain()
	write(t, filepath.Join(top, "moved/deeper/b"), "")

	// Assert
	tree.expect(InFolder, filepath.Join(top, "moved/deeper"))
}

func TestNewRulesCountFromThenOn(t *testing.T) {
	t.Parallel()
	// Arrange
	top := project(t)
	tree := watchTree(t, New(), top)

	// Act
	write(t, filepath.Join(top, ".gitignore"), "src\n")
	tree.expect(RulesChanged, top)
	time.Sleep(3 * soon)
	tree.drain()
	write(t, filepath.Join(top, "vendor/package/a"), "")
	tree.expect(InFolder, filepath.Join(top, "vendor/package"))
	write(t, filepath.Join(top, "src/deep/a"), "")

	// Assert
	tree.expectNothingIn(filepath.Join(top, "src"))
}

func TestAProjectThatIsDeletedSaysSo(t *testing.T) {
	t.Parallel()
	// Arrange
	top := project(t)
	tree := watchTree(t, New(), top)

	// Act
	must(t, os.Rename(top, top+"-moved"))

	// Assert
	tree.expect(RootGone, top)
	must(t, os.Rename(top+"-moved", top))
}

func TestALinkDoesNotLeadOutOfTheProject(t *testing.T) {
	t.Parallel()
	// Arrange
	top, elsewhere := project(t), t.TempDir()
	must(t, os.Symlink(elsewhere, filepath.Join(top, "elsewhere")))
	must(t, os.Symlink("..", filepath.Join(top, "src/loop")))
	tree := watchTree(t, New(), top)

	// Act
	write(t, filepath.Join(elsewhere, "a"), "")

	// Assert
	time.Sleep(2 * soon)
	if found := tree.drain(); len(found) > 0 {
		t.Errorf("heard %v", found)
	}
}

func TestThousandsOfChangesAtOnceAreAllHeard(t *testing.T) {
	t.Parallel()
	// Arrange
	top := project(t)
	tree := watchTree(t, New(), top)
	var folders []string
	for i := range 300 {
		folders = append(folders, filepath.Join(top, "src", fmt.Sprint(i%20), fmt.Sprint(i)))
	}

	// Act
	for _, folder := range folders {
		must(t, os.MkdirAll(folder, 0o700))
		for i := range 30 {
			write(t, filepath.Join(folder, fmt.Sprint(i)), "")
		}
	}

	// Assert
	time.Sleep(5 * soon)
	found := tree.drain()
	for _, folder := range folders {
		if !slices.ContainsFunc(found, func(c TreeChange) bool {
			return (c.Event == InFolder && c.Folder == folder) || (c.Event == Below && IsWithin(c.Folder, folder))
		}) {
			t.Fatalf("missed %s", folder)
		}
	}
}

func watchFolder(t *testing.T, watcher *Watcher, path string) (events chan FolderEvent, stop func()) {
	t.Helper()
	events = make(chan FolderEvent, 1000)
	stop, err := watcher.Folder(path, func(event FolderEvent) { events <- event })
	must(t, err)
	t.Cleanup(stop)
	return events, stop
}

func expectEvent(t *testing.T, events chan FolderEvent, want FolderEvent) {
	t.Helper()
	select {
	case event := <-events:
		if event != want {
			t.Errorf("heard %v, want %v", event, want)
		}
	case <-time.After(soon):
		t.Error("nothing was heard in time")
	}
	time.Sleep(20 * time.Millisecond)
	for len(events) > 0 {
		<-events
	}
}

func TestAFolderIsWatchedAloneUntilStopped(t *testing.T) {
	t.Parallel()
	// Arrange
	top := project(t)
	watcher := New()
	events, stop := watchFolder(t, watcher, filepath.Join(top, "vendor"))
	others, _ := watchFolder(t, watcher, filepath.Join(top, "vendor"))

	// Act and assert
	write(t, filepath.Join(top, "vendor/a"), "")
	expectEvent(t, events, EntriesChanged)
	expectEvent(t, others, EntriesChanged)
	write(t, filepath.Join(top, "vendor/package/a"), "")
	time.Sleep(soon)
	if len(events) > 0 {
		t.Error("heard a change in a folder below it")
	}
	stop()
	must(t, os.Remove(filepath.Join(top, "vendor/a")))
	expectEvent(t, others, EntriesChanged)
	if len(events) > 0 {
		t.Error("heard a change after stopping")
	}
	must(t, os.RemoveAll(filepath.Join(top, "vendor")))
	time.Sleep(soon)
	last := FolderEvent(-1)
	for len(others) > 0 {
		last = <-others
	}
	if last != Gone {
		t.Errorf("once it was deleted, heard %v last", last)
	}
}

func TestAFolderThatIsNotThereCannotBeWatched(t *testing.T) {
	t.Parallel()
	// Act
	watcher := New()
	_, missing := watcher.Folder(filepath.Join(t.TempDir(), "gone"), func(FolderEvent) {})
	_, tree := watcher.Tree(filepath.Join(t.TempDir(), "gone"), nil, func(TreeChange) {})

	// Assert
	if !errors.Is(missing, os.ErrNotExist) || tree == nil {
		t.Errorf("got %v and %v", missing, tree)
	}
}
