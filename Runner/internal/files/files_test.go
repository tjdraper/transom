package files

import (
	"log/slog"
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// smallTrash stands in for the system's, so a test never fills a real one.
type smallTrash struct{ refused string }

func (s smallTrash) take(path string) (string, error) {
	if filepath.Base(path) == s.refused {
		return "", protocol.NoTrash()
	}
	return "", os.Remove(path)
}

func (s smallTrash) putBack(string, string) error {
	return protocol.Failed()
}

func newFiles() *Files {
	return &Files{
		access: access.New("/home/sam"), log: slog.New(slog.DiscardHandler),
		withoutEdits: func(_ string, change func() *protocol.Error) *protocol.Error { return change() },
	}
}

func write(t *testing.T, path, text string) {
	t.Helper()
	must(t, os.MkdirAll(filepath.Dir(path), 0o700))
	must(t, os.WriteFile(path, []byte(text), 0o600))
}

func must(t *testing.T, err error) {
	t.Helper()
	if err != nil {
		t.Fatal(err)
	}
}

func allowed(t *testing.T, refusal *protocol.Error) {
	t.Helper()
	if refusal != nil {
		t.Fatalf("refused: %v %s", refusal, refusal.Data)
	}
}

func refused(t *testing.T, refusal *protocol.Error, code protocol.Code, data string) {
	t.Helper()
	if refusal == nil || refusal.Code != code || string(refusal.Data) != data {
		t.Errorf("got %+v, want %v %s", refusal, code, data)
	}
}

func expectText(t *testing.T, path, want string) {
	t.Helper()
	got, err := os.ReadFile(path) //nolint:gosec // G304: the test's own.
	if err != nil || string(got) != want {
		t.Errorf("got %q, %v, want %q", got, err, want)
	}
}

func expectOnly(t *testing.T, folder string, want ...string) {
	t.Helper()
	entries, err := os.ReadDir(folder)
	must(t, err)
	var names []string
	for _, entry := range entries {
		names = append(names, entry.Name())
	}
	if strings.Join(names, "|") != strings.Join(want, "|") {
		t.Errorf("the folder has %q, want %q", names, want)
	}
}

func TestCreateMakesTheFoldersAboveIt(t *testing.T) {
	// Arrange
	folder := t.TempDir()

	// Act
	file := newFiles().Create(t.Context(), protocol.CreateFile{Path: filepath.Join(folder, "a/b/Cart.php"), Kind: "file"})
	made := newFiles().Create(t.Context(), protocol.CreateFile{Path: filepath.Join(folder, "a/c/d"), Kind: "folder"})

	// Assert
	allowed(t, file)
	allowed(t, made)
	expectText(t, filepath.Join(folder, "a/b/Cart.php"), "")
	expectOnly(t, filepath.Join(folder, "a/c/d"))
}

func TestNothingThereIsEverReplaced(t *testing.T) {
	folder := t.TempDir()
	in := func(name string) string { return filepath.Join(folder, name) }
	write(t, in("from"), "from")
	write(t, in("folder/inside"), "inside")
	must(t, os.Mkdir(in("empty"), 0o700))
	write(t, in("to"), "to")
	must(t, os.Symlink("nowhere", in("dangling")))
	files, ctx := newFiles(), t.Context()
	tests := map[string]*protocol.Error{
		"a file made over a file":        files.Create(ctx, protocol.CreateFile{Path: in("to"), Kind: "file"}),
		"a folder made over a folder":    files.Create(ctx, protocol.CreateFile{Path: in("folder"), Kind: "folder"}),
		"a file made over a broken link": files.Create(ctx, protocol.CreateFile{Path: in("dangling"), Kind: "file"}),
		"a file moved over a file":       files.Move(ctx, protocol.FromTo{From: in("from"), To: in("to")}),
		"a file moved over a link":       files.Move(ctx, protocol.FromTo{From: in("from"), To: in("dangling")}),
		"a folder moved over an empty":   files.Move(ctx, protocol.FromTo{From: in("folder"), To: in("empty")}),
		"a file copied over a file":      files.Duplicate(ctx, copying(in("from"), in("to"))),
		"a folder copied over an empty":  files.Duplicate(ctx, copying(in("folder"), in("empty"))),
		"a file copied over itself":      files.Duplicate(ctx, copying(in("from"), in("from"))),
	}
	for name, refusal := range tests {
		t.Run(name, func(t *testing.T) { refused(t, refusal, protocol.CodeAlreadyExists, "") })
	}
	expectText(t, in("from"), "from")
	expectText(t, in("to"), "to")
	expectText(t, in("folder/inside"), "inside")
	expectOnly(t, folder, "dangling", "empty", "folder", "from", "to")
}

func TestADiskThatCannotRefuseStillReplacesNothing(t *testing.T) {
	// Arrange
	folder := t.TempDir()
	in := func(name string) string { return filepath.Join(folder, name) }
	write(t, in("from"), "from")
	write(t, in("to"), "to")
	write(t, in("folder/inside"), "inside")
	must(t, os.Mkdir(in("empty"), 0o700))

	// Act
	overFile := claimAndRename(in("from"), in("to"))
	overFolder := claimAndRename(in("folder"), in("empty"))
	file := claimAndRename(in("from"), in("file"))
	moved := claimAndRename(in("folder"), in("moved"))

	// Assert
	if !os.IsExist(overFile) || !os.IsExist(overFolder) || file != nil || moved != nil {
		t.Errorf("got %v, %v, %v, %v", overFile, overFolder, file, moved)
	}
	expectText(t, in("to"), "to")
	expectText(t, in("file"), "from")
	expectText(t, in("moved/inside"), "inside")
	expectOnly(t, folder, "empty", "file", "moved", "to")
}

func TestARenameCanChangeOnlyCase(t *testing.T) {
	// Arrange
	folder := t.TempDir()
	write(t, filepath.Join(folder, "cart.php"), "cart")

	// Act
	refusal := newFiles().Move(t.Context(), protocol.FromTo{From: filepath.Join(folder, "cart.php"), To: filepath.Join(folder, "Cart.php")})

	// Assert
	allowed(t, refusal)
	expectOnly(t, folder, "Cart.php")
	expectText(t, filepath.Join(folder, "Cart.php"), "cart")
}

func TestTwoHardLinksAreNotOneNameInTwoCases(t *testing.T) {
	// Arrange
	folder := t.TempDir()
	write(t, filepath.Join(folder, "one"), "text")
	must(t, os.Link(filepath.Join(folder, "one"), filepath.Join(folder, "two")))

	// Act
	refusal := newFiles().Move(t.Context(), protocol.FromTo{From: filepath.Join(folder, "one"), To: filepath.Join(folder, "two")})

	// Assert
	refused(t, refusal, protocol.CodeAlreadyExists, "")
	expectOnly(t, folder, "one", "two")
}

func TestMovingALinkLeavesWhatItLeadsTo(t *testing.T) {
	// Arrange
	folder := t.TempDir()
	write(t, filepath.Join(folder, "real/inside"), "inside")
	must(t, os.Symlink("real", filepath.Join(folder, "link")))

	// Act
	refusal := newFiles().Move(t.Context(), protocol.FromTo{From: filepath.Join(folder, "link"), To: filepath.Join(folder, "moved")})

	// Assert
	allowed(t, refusal)
	target, err := os.Readlink(filepath.Join(folder, "moved"))
	if err != nil || target != "real" {
		t.Errorf("got %q, %v", target, err)
	}
	expectOnly(t, folder, "moved", "real")
}

func TestDuplicateCopiesEverythingInAFolder(t *testing.T) {
	// Arrange
	folder := t.TempDir()
	in := func(name string) string { return filepath.Join(folder, name) }
	write(t, in("from/src/run.sh"), "echo\r\n\x00")
	must(t, os.Chmod(in("from/src/run.sh"), 0o755)) //nolint:gosec // G302: the copy has to keep it.
	then := time.Date(2020, 1, 2, 3, 4, 5, 0, time.UTC)
	must(t, os.Chtimes(in("from/src/run.sh"), then, then))
	must(t, os.Symlink("src/run.sh", in("from/link")))

	// Act
	refusal := newFiles().Duplicate(t.Context(), copying(in("from"), in("from copy")))

	// Assert
	allowed(t, refusal)
	expectText(t, in("from copy/src/run.sh"), "echo\r\n\x00")
	info, err := os.Stat(in("from copy/src/run.sh"))
	must(t, err)
	if info.Mode() != 0o755 || !info.ModTime().Equal(then) {
		t.Errorf("the copy has %v and %v", info.Mode(), info.ModTime())
	}
	if target, err := os.Readlink(in("from copy/link")); err != nil || target != "src/run.sh" {
		t.Errorf("the link got %q, %v", target, err)
	}
	expectOnly(t, folder, "from", "from copy")
}

func TestWhatCannotBeMovedIsRefused(t *testing.T) {
	folder := t.TempDir()
	in := func(name string) string { return filepath.Join(folder, name) }
	write(t, in("from/file"), "")
	write(t, in("shut/file"), "")
	must(t, os.Chmod(in("shut"), 0o500))                       //nolint:gosec // G302: it's to be read, and not written.
	t.Cleanup(func() { must(t, os.Chmod(in("shut"), 0o700)) }) //nolint:gosec // G302: so it can be cleaned up.
	tests := map[string]struct {
		asked protocol.FromTo
		code  protocol.Code
		data  string
	}{
		"from nothing":        {protocol.FromTo{From: in("gone"), To: in("to")}, protocol.CodeNotFound, `{"kind":"path"}`},
		"into no folder":      {protocol.FromTo{From: in("from"), To: in("gone/to")}, protocol.CodeNotFound, `{"kind":"path"}`},
		"into itself":         {protocol.FromTo{From: in("from"), To: in("from/to")}, protocol.CodeInvalidParams, ""},
		"into a shut folder":  {protocol.FromTo{From: in("from"), To: in("shut/to")}, protocol.CodeWriteFailed, `{"reason":"denied"}`},
		"to a relative path":  {protocol.FromTo{From: in("from"), To: "to"}, protocol.CodeInvalidParams, ""},
		"to a name with zero": {protocol.FromTo{From: in("from"), To: in("to\x00")}, protocol.CodeInvalidParams, ""},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			refused(t, newFiles().Move(t.Context(), test.asked), test.code, test.data)
			refused(t, newFiles().Duplicate(t.Context(), protocol.DuplicateFile{FromTo: test.asked}), test.code, test.data)
		})
	}
	expectOnly(t, folder, "from", "shut")
	expectOnly(t, in("shut"), "file")
}

func TestDeletingForGoodLeavesWhatALinkLeadsTo(t *testing.T) {
	// Arrange
	folder := t.TempDir()
	in := func(name string) string { return filepath.Join(folder, name) }
	write(t, in("kept/file"), "kept")
	write(t, in("old/file"), "")
	must(t, os.Symlink(in("kept"), in("old/link")))
	must(t, os.Symlink(in("kept"), in("link")))

	// Act
	result, refusal := newFiles().Delete(t.Context(), protocol.DeleteFiles{
		Paths: []string{in("old"), in("gone"), in("link")}, Permanently: true,
	})

	// Assert
	allowed(t, refusal)
	if len(result.Files) != 3 || result.Files[0].Error != nil || result.Files[2].Error != nil {
		t.Errorf("got %+v", result.Files)
	}
	refused(t, result.Files[1].Error, protocol.CodeNotFound, `{"kind":"path"}`)
	expectOnly(t, folder, "kept")
	expectText(t, in("kept/file"), "kept")
}

func TestDeletingWithoutATrashAsksFirst(t *testing.T) {
	// Arrange
	folder := t.TempDir()
	write(t, filepath.Join(folder, "a"), "")
	write(t, filepath.Join(folder, "b"), "")
	asked := protocol.DeleteFiles{Paths: []string{filepath.Join(folder, "a"), filepath.Join(folder, "b")}}
	some := newFiles()
	some.trash = smallTrash{refused: "a"}

	// Act
	_, none := newFiles().Delete(t.Context(), asked)
	expectOnly(t, folder, "a", "b")
	result, refusal := some.Delete(t.Context(), asked)

	// Assert
	refused(t, none, protocol.CodeNoTrash, "")
	allowed(t, refusal)
	refused(t, result.Files[0].Error, protocol.CodeNoTrash, "")
	expectOnly(t, folder, "a")
}

// This asks only the rule. Handing such a path to Delete would test it with what it protects.
func TestTheHomeFolderIsTooMuchToDelete(t *testing.T) {
	for path, want := range map[string]bool{
		"/": true, "/home": true, "/home/sam": true, "/home/sam/": true, "/home/sam/../sam": true, "/home/sam/shop/../..": true,
		"/home/sam/shop": false, "/home/sammy": false, "/home/sa": false, "/srv": false,
	} {
		if got := isTooMuch(path, "/home/sam"); got != want {
			t.Errorf("%s: got %v", path, got)
		}
	}
}

func TestReadGivesPartsOfOneRevision(t *testing.T) {
	// Arrange
	path := filepath.Join(t.TempDir(), "logo.png")
	write(t, path, "\x89PNG\r\n\x1a\n")

	// Act
	first, refusal := newFiles().Read(t.Context(), protocol.ReadFile{Path: path, Length: 4})
	allowed(t, refusal)
	rest, refusal := newFiles().Read(t.Context(), protocol.ReadFile{Path: path, Offset: 4, Length: 100, Revision: first.Revision})
	allowed(t, refusal)
	past, refusal := newFiles().Read(t.Context(), protocol.ReadFile{Path: path, Offset: 100, Length: 4})
	allowed(t, refusal)
	info, err := os.Stat(path)
	must(t, err)
	time.Sleep(20 * time.Millisecond)
	write(t, path, "\x89GIF\r\n\x1a\n")
	must(t, os.Chtimes(path, info.ModTime(), info.ModTime()))
	_, changed := newFiles().Read(t.Context(), protocol.ReadFile{Path: path, Offset: 4, Length: 4, Revision: first.Revision})

	// Assert
	if string(first.Data)+string(rest.Data) != "\x89PNG\r\n\x1a\n" || first.Size != 8 || rest.Revision != first.Revision || len(past.Data) != 0 {
		t.Errorf("got %+v, %+v, and %+v", first, rest, past)
	}
	refused(t, changed, protocol.CodeOutOfDate, "")
}

func TestReadRefusesWhatIsNotAFile(t *testing.T) {
	folder := t.TempDir()
	pipe := filepath.Join(folder, "pipe")
	must(t, syscall.Mkfifo(pipe, 0o600))
	shut := filepath.Join(folder, "shut")
	write(t, shut, "")
	must(t, os.Chmod(shut, 0))
	tests := map[string]struct {
		asked protocol.ReadFile
		code  protocol.Code
		data  string
	}{
		"a folder":         {protocol.ReadFile{Path: folder, Length: 1}, protocol.CodeUnreadable, `{"reason":"wrongKind"}`},
		"a pipe":           {protocol.ReadFile{Path: pipe, Length: 1}, protocol.CodeUnreadable, `{"reason":"wrongKind"}`},
		"one it can't":     {protocol.ReadFile{Path: shut, Length: 1}, protocol.CodeUnreadable, `{"reason":"denied"}`},
		"nothing":          {protocol.ReadFile{Path: filepath.Join(folder, "gone"), Length: 1}, protocol.CodeNotFound, `{"kind":"path"}`},
		"too much":         {protocol.ReadFile{Path: shut, Length: 1<<20 + 1}, protocol.CodeInvalidParams, ""},
		"before its start": {protocol.ReadFile{Path: shut, Offset: -1}, protocol.CodeInvalidParams, ""},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			_, refusal := newFiles().Read(t.Context(), test.asked)
			refused(t, refusal, test.code, test.data)
		})
	}
}

func copying(from, to string) protocol.DuplicateFile {
	return protocol.DuplicateFile{FromTo: protocol.FromTo{From: from, To: to}}
}
