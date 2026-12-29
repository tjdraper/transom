package editorconfig

import (
	"context"
	"log/slog"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

const soon = 200 * time.Millisecond

func must(t *testing.T, err error) {
	t.Helper()
	if err != nil {
		t.Fatal(err)
	}
}

func write(t *testing.T, path, text string) {
	t.Helper()
	must(t, os.MkdirAll(filepath.Dir(path), 0o700))
	must(t, os.WriteFile(path, []byte(text), 0o600))
}

func folderOf(t *testing.T) string {
	t.Helper()
	folder, err := filepath.EvalSymlinks(t.TempDir())
	must(t, err)
	return folder
}

// textsFor leaves out whatever is above top, which belongs to the computer running the test.
func textsFor(t *testing.T, reader *Reader, top, path string) []string {
	t.Helper()
	found, refusal := reader.Read(t.Context(), path)
	if refusal != nil {
		t.Fatal(refusal)
	}
	var texts []string
	for _, file := range found.Files {
		if strings.HasPrefix(file.Path, top) {
			texts = append(texts, file.Text)
		}
	}
	return texts
}

func TestTheNearestComesFirst(t *testing.T) {
	t.Parallel()
	// Arrange
	top := folderOf(t)
	write(t, filepath.Join(top, ".editorconfig"), "top")
	write(t, filepath.Join(top, "a/b/.editorconfig"), "\xEF\xBB\xBFnearest")
	reader := &Reader{Access: access.New(top)}

	// Act
	texts := textsFor(t, reader, top, filepath.Join(top, "a/b/missing/new.txt"))

	// Assert
	if !slices.Equal(texts, []string{"nearest", "top"}) {
		t.Errorf("got %q", texts)
	}
}

func TestWhatCannotBeReadIsLeftOut(t *testing.T) {
	t.Parallel()
	// Arrange
	top := folderOf(t)
	write(t, filepath.Join(top, ".editorconfig"), strings.Repeat("a", largestFile))
	write(t, filepath.Join(top, "large/.editorconfig"), strings.Repeat("a", largestFile+1))
	write(t, filepath.Join(top, "large/binary/.editorconfig"), "a\x00b")
	denied := filepath.Join(top, "large/binary/denied/.editorconfig")
	write(t, denied, "secret")
	must(t, os.Chmod(denied, 0))
	pipe := filepath.Join(top, "large/binary/denied/pipe")
	must(t, os.Mkdir(pipe, 0o700))
	must(t, syscall.Mkfifo(filepath.Join(pipe, ".editorconfig"), 0o600))
	device := filepath.Join(pipe, "device")
	must(t, os.Mkdir(device, 0o700))
	must(t, os.Symlink("/dev/zero", filepath.Join(device, ".editorconfig")))
	folder := filepath.Join(device, "folder")
	must(t, os.MkdirAll(filepath.Join(folder, ".editorconfig"), 0o700))
	reader := &Reader{Access: access.New(top)}

	// Act
	texts := textsFor(t, reader, top, filepath.Join(folder, "a.txt"))

	// Assert
	want := 1
	if os.Geteuid() == 0 {
		want = 2 // Root reads what has no permissions.
	}
	if len(texts) != want || len(texts[len(texts)-1]) != largestFile {
		t.Errorf("got %d files", len(texts))
	}
}

func TestAFolderMacOSGuardsIsNotAskedAboutForALink(t *testing.T) {
	t.Parallel()
	// Arrange
	home := folderOf(t)
	write(t, filepath.Join(home, "Documents/kept"), "guarded")
	write(t, filepath.Join(home, "Documents/shop/.editorconfig"), "inside")
	must(t, os.MkdirAll(filepath.Join(home, "code"), 0o700))
	must(t, os.Symlink(filepath.Join(home, "Documents/kept"), filepath.Join(home, ".editorconfig")))
	reader := &Reader{Access: access.New(home)}
	reader.Access.IsMac = true

	// Act
	outside := textsFor(t, reader, home, filepath.Join(home, "code/a.txt"))
	inside := textsFor(t, reader, home, filepath.Join(home, "Documents/shop/a.txt"))

	// Assert
	if outside != nil || !slices.Equal(inside, []string{"inside", "guarded"}) {
		t.Errorf("got %q and %q", outside, inside)
	}
}

type heard struct {
	t       *testing.T
	changes chan struct{}
}

func (h heard) expect(what string) {
	h.t.Helper()
	select {
	case <-h.changes:
	case <-time.After(5 * time.Second):
		h.t.Fatalf("%s: nothing was heard", what)
	}
	time.Sleep(soon)
	for {
		select {
		case <-h.changes:
		default:
			return
		}
	}
}

func (h heard) expectNothing(what string) {
	h.t.Helper()
	select {
	case <-h.changes:
		h.t.Errorf("%s: a change was heard", what)
	case <-time.After(2 * soon):
	}
}

func TestChangesUpToTheRootAreHeard(t *testing.T) {
	t.Parallel()
	// Arrange
	above := folderOf(t)
	root := filepath.Join(above, "shop")
	path := filepath.Join(root, "src/new/a.txt")
	nearest := filepath.Join(root, "src/new/.editorconfig")
	atRoot := filepath.Join(root, ".editorconfig")
	must(t, os.MkdirAll(filepath.Join(root, "src"), 0o700))
	write(t, atRoot, "one")
	reader := &Reader{Access: access.New(above)}
	watcher := watching.New()
	ctx, stop := context.WithCancel(t.Context())
	defer stop()
	changes := heard{t, make(chan struct{}, 100)}
	follower := reader.Follow(ctx, watcher, root, slog.New(slog.DiscardHandler), func() { changes.changes <- struct{}{} })
	follower.Add(ctx, path)
	follower.Add(ctx, path)

	// Act and assert
	write(t, atRoot, "two")
	changes.expect("written in place")
	write(t, atRoot, "two")
	write(t, filepath.Join(root, "src/other"), "x")
	write(t, filepath.Join(above, ".editorconfig"), "above the root")
	changes.expectNothing("unrelated changes")
	write(t, nearest, "three")
	changes.expect("made, with its folder")
	must(t, os.Remove(nearest))
	changes.expect("deleted")
	must(t, os.Rename(filepath.Join(root, "src"), filepath.Join(root, "away")))
	changes.expectNothing("a folder with none going")
	write(t, nearest, "four")
	changes.expect("made after its folder came back")
	must(t, os.RemoveAll(filepath.Join(root, "src")))
	changes.expect("deleted with its folder")

	stop()
	write(t, atRoot, "five")
	changes.expectNothing("stopped")
	for range 100 {
		if !watcher.IsWatching() {
			return
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Error("something is still watched")
}
