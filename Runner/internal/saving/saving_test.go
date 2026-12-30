package saving

import (
	"errors"
	"fmt"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"testing"
	"time"

	"golang.org/x/sys/unix"

	"github.com/tjdraper/transom/Runner/internal/files"
	"github.com/tjdraper/transom/Runner/internal/rope"
)

func must(t *testing.T, err error) {
	t.Helper()
	if err != nil {
		t.Fatal(err)
	}
}

func fileWith(t *testing.T, text string) (path string, asRead Identity) {
	t.Helper()
	path = filepath.Join(t.TempDir(), "notes.txt")
	must(t, os.WriteFile(path, []byte(text), 0o600))
	return path, identityAt(t, path)
}

func identityAt(t *testing.T, path string) Identity {
	t.Helper()
	info, err := os.Stat(path)
	must(t, err)
	return IdentityOf(info)
}

func expect(t *testing.T, path, want string) {
	t.Helper()
	got, err := os.ReadFile(path) //nolint:gosec // G304: the test's own file.
	if err != nil || string(got) != want {
		t.Errorf("the file has %q, %v, not %q", got, err, want)
	}
	entries, err := os.ReadDir(filepath.Dir(path))
	must(t, err)
	for _, entry := range entries {
		if files.IsPartial(entry.Name()) {
			t.Errorf("%s was left behind", entry.Name())
		}
	}
}

func unclaimed(string) {}

func TestReplacingKeepsEverythingElseAboutAFile(t *testing.T) {
	// Arrange
	path, _ := fileWith(t, "old\n")
	must(t, unix.Setxattr(path, "user.transom", []byte("kept"), 0))
	groups, err := os.Getgroups()
	must(t, err)
	group := slices.Max(groups)
	must(t, os.Chown(path, -1, group))
	must(t, os.Chmod(path, 0o751)) //nolint:gosec // G302: an unusual mode is the point.

	// Act
	_, _, err = Replace(path, rope.New("new\n"), identityAt(t, path), unclaimed)

	// Assert
	must(t, err)
	expect(t, path, "new\n")
	info, err := os.Stat(path)
	must(t, err)
	value := make([]byte, 16)
	size, err := unix.Getxattr(path, "user.transom", value)
	if info.Mode().Perm() != 0o751 || int(info.Sys().(*syscall.Stat_t).Gid) != group || err != nil || string(value[:size]) != "kept" {
		t.Errorf("it has the mode %v, the group %d, and %q, %v", info.Mode(), info.Sys().(*syscall.Stat_t).Gid, value[:max(size, 0)], err)
	}
	if time.Since(info.ModTime()) > time.Minute {
		t.Errorf("it says it was modified %v", info.ModTime())
	}
}

func TestReplacingAsRootKeepsTheOwner(t *testing.T) {
	if os.Getuid() != 0 {
		t.Skip("only root can give a file to someone else")
	}
	// Arrange
	path, _ := fileWith(t, "old\n")
	must(t, os.Chown(path, 1234, 2345))

	// Act
	_, _, err := Replace(path, rope.New("new\n"), identityAt(t, path), unclaimed)

	// Assert
	must(t, err)
	expect(t, path, "new\n")
	info, err := os.Stat(path)
	must(t, err)
	if owner := info.Sys().(*syscall.Stat_t); owner.Uid != 1234 || owner.Gid != 2345 {
		t.Errorf("it belongs to %d and %d", owner.Uid, owner.Gid)
	}
}

func TestAFileThatChangedIsNeverReplaced(t *testing.T) {
	path, asRead := fileWith(t, "old\n")
	tests := map[string]func(string){
		"before it's looked at": func(string) {},
		"just before the swap":  nil,
	}
	for name, claim := range tests {
		t.Run(name, func(t *testing.T) {
			// Arrange
			change := func(string) { must(t, os.WriteFile(path, []byte("theirs, "+name), 0o600)) }
			if claim != nil {
				change("")
			} else {
				claim, asRead = change, identityAt(t, path)
			}

			// Act
			_, _, err := Replace(path, rope.New("mine\n"), asRead, claim)

			// Assert
			if !errors.Is(err, ErrChanged) {
				t.Errorf("got %v", err)
			}
			expect(t, path, "theirs, "+name)
		})
	}
}

func TestAFileThatOthersWouldMissIsNotReplaced(t *testing.T) {
	// Arrange
	linked, linkedAsRead := fileWith(t, "old\n")
	must(t, os.Link(linked, linked+"-too"))
	enclosed, enclosedAsRead := fileWith(t, "old\n")
	must(t, os.Chmod(filepath.Dir(enclosed), 0o500))               //nolint:gosec // G302: a folder needs its search bit.
	defer func() { _ = os.Chmod(filepath.Dir(enclosed), 0o700) }() //nolint:gosec // G302: the same.
	locked, _ := fileWith(t, "old\n")
	must(t, os.Chmod(locked, 0o400))
	lockedAsRead := identityAt(t, locked)

	// Act
	_, _, throughLink := Replace(linked, rope.New("new\n"), linkedAsRead, unclaimed)
	_, _, inFolder := Replace(enclosed, rope.New("new\n"), enclosedAsRead, unclaimed)
	_, _, readOnly := Replace(locked, rope.New("new\n"), lockedAsRead, unclaimed)

	// Assert
	if !errors.Is(throughLink, ErrInPlace) {
		t.Errorf("one with two names got %v", throughLink)
	}
	if os.Getuid() != 0 && (!errors.Is(inFolder, ErrInPlace) || !errors.Is(readOnly, unix.EACCES)) {
		t.Errorf("one in a folder that can't be written to got %v, and a read-only one %v", inFolder, readOnly)
	}
	expect(t, linked, "old\n")
}

func TestMakingAFileNeverReplacesOne(t *testing.T) {
	// Arrange
	path := filepath.Join(t.TempDir(), "new", "folder", "notes.txt")

	// Act
	_, made := Make(path, rope.New("one\n"), unclaimed)
	_, again := Make(path, rope.New("two\n"), unclaimed)

	// Assert
	if made != nil || !errors.Is(again, ErrChanged) {
		t.Errorf("got %v, then %v", made, again)
	}
	expect(t, path, "one\n")
}

func TestWritingInPlaceKeepsTheFileItself(t *testing.T) {
	for _, texts := range [][2]string{{"old\n", "longer than before\n"}, {"longer than before\n", "new\n"}, {"old\n", ""}, {"", "new\n"}} {
		// Arrange
		path, asRead := fileWith(t, texts[0])
		must(t, os.Link(path, path+"-too"))

		// Act
		_, err := InPlace(path, rope.New(texts[0]), rope.New(texts[1]), asRead)
		_, changed := InPlace(path, rope.New(texts[1]), rope.New("late"), asRead)

		// Assert
		must(t, err)
		expect(t, path, texts[1])
		expect(t, path+"-too", texts[1])
		if !errors.Is(changed, ErrChanged) {
			t.Errorf("a second save, of what was there before the first, got %v", changed)
		}
	}
}

func TestAWriteInPlaceThatWasCutOffIsFinished(t *testing.T) {
	for _, texts := range [][2]string{{"abcdefgh", "ABCD"}, {"abcd", "ABCDEFGH"}, {"abcd", "ABCD"}} {
		old, data := []byte(texts[0]), []byte(texts[1])
		shared := min(len(old), len(data))
		var states [][]byte
		for tail := shared; tail <= len(data); tail++ {
			if tail > shared {
				states = append(states, slices.Concat(old, data[shared:tail]))
			}
		}
		for done := 1; done <= shared; done++ {
			states = append(states, slices.Concat(data[:done], old[done:], data[shared:]))
		}
		for _, left := range states {
			// Arrange
			path, _ := fileWith(t, string(left))

			// Act
			isDone, err := Finish(path, rope.New(texts[0]), rope.New(texts[1]))

			// Assert
			if err != nil || !isDone {
				t.Errorf("%q, on the way from %q to %q, got %t, %v", left, old, data, isDone, err)
			}
			expect(t, path, texts[1])
		}
	}
}

func TestFinishingLeavesAnotherProgramsTextAlone(t *testing.T) {
	for _, left := range []string{"abcd", "abXd", "", "ab", "abcdefghijk"} {
		// Arrange
		path, _ := fileWith(t, left)

		// Act
		isDone, err := Finish(path, rope.New("abcd"), rope.New("ABCDEFGH"))

		// Assert
		if err != nil || isDone {
			t.Errorf("%q got %t, %v", left, isDone, err)
		}
		expect(t, path, left)
	}
}

func TestContainersSayWhatTheyHaveMounted(t *testing.T) {
	// Arrange
	folder, err := os.MkdirTemp("/tmp", "transom") // A test's own folder has too long a path for a socket on a Mac.
	must(t, err)
	t.Cleanup(func() { _ = os.RemoveAll(folder) })
	socket := filepath.Join(folder, "docker.sock")
	listener, err := (&net.ListenConfig{}).Listen(t.Context(), "unix", socket)
	must(t, err)
	server := &http.Server{ReadHeaderTimeout: time.Second, Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/containers/json" {
			_, _ = fmt.Fprint(w, `[{"Mounts":[{"Type":"bind","Source":"/shop/php.ini"},{"Type":"volume","Source":"/v"},{"Type":"bind","Source":"/host_mnt/Users/sam/.env"}]}]`)
		}
	})}
	go func() { _ = server.Serve(listener) }()
	t.Cleanup(func() { _ = server.Close() })

	// Act
	mounted := MountedIn(t.Context(), []string{filepath.Join(folder, "missing.sock"), socket})

	// Assert
	if !mounted["/shop/php.ini"] || !mounted["/Users/sam/.env"] || mounted["/v"] {
		t.Errorf("got %v", mounted)
	}
}

func TestATextThatIsLargeIsWrittenWhole(t *testing.T) {
	// Arrange
	path, asRead := fileWith(t, "old")
	data := strings.Repeat(strings.Repeat("x", 99)+"\n", 1<<16)

	// Act
	_, _, err := Replace(path, rope.New(data), asRead, unclaimed)

	// Assert
	must(t, err)
	expect(t, path, data)
}
