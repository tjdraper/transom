package files

import (
	"bytes"
	"errors"
	"math/rand/v2"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// folderTrash keeps what it takes, so it can be put back.
type folderTrash struct{ folder string }

func (f folderTrash) take(path string) (string, error) {
	trashed := filepath.Join(f.folder, filepath.Base(PartialIn(""))+filepath.Base(path))
	return trashed, os.Rename(path, trashed)
}

func (f folderTrash) putBack(trashed, path string) error {
	return Rename(trashed, path)
}

type copier struct {
	*Uploads

	t      *testing.T
	folder string
	trash  string
}

func newCopier(t *testing.T) copier {
	t.Helper()
	files, trash := newFiles(), t.TempDir()
	files.trash = folderTrash{folder: trash}
	files.claims = filepath.Join(t.TempDir(), "partials")
	return copier{Uploads: files.NewUploads(), t: t, folder: t.TempDir(), trash: trash}
}

func (c copier) in(name string) string {
	return filepath.Join(c.folder, name)
}

func (c copier) send(text string) {
	c.t.Helper()
	allowed(c.t, c.Send(c.t.Context(), protocol.SendFile{UploadID: "a", Folder: c.folder, Data: []byte(text)}))
}

func (c copier) put(id, name string, size int, how protocol.Placing) *protocol.Error {
	c.t.Helper()
	return c.Put(c.t.Context(), protocol.PutFile{Placing: how, UploadID: id, Path: c.in(name), Size: int64(size)})
}

func (c copier) revision(name string) string {
	c.t.Helper()
	found, refusal := c.files.Look(c.t.Context(), c.in(name))
	allowed(c.t, refusal)
	return found.Revision
}

func (c copier) undo(id string) []protocol.FileOutcome {
	c.t.Helper()
	result, refusal := c.files.UndoAdding(c.t.Context(), protocol.UndoAdding{GroupID: id})
	allowed(c.t, refusal)
	return result.Files
}

func TestWhatIsSentArrivesByteForByte(t *testing.T) {
	// Arrange
	c := newCopier(t)
	source := rand.NewChaCha8([32]byte{6})
	random := rand.New(source) //nolint:gosec // G404: only for the test's own bytes.
	want := make([]byte, 3<<20+7)
	_, _ = source.Read(want)
	then := time.Date(2026, 3, 1, 9, 30, 0, 123_000_000, time.UTC)

	// Act. It's started over halfway, as when the file changes while it's read.
	allowed(t, c.Send(t.Context(), protocol.SendFile{UploadID: "a", Folder: c.folder, Data: []byte("an older version")}))
	for at := 0; at < len(want); {
		size := min(random.IntN(sendAtMost)+1, len(want)-at)
		allowed(t, c.Send(t.Context(), protocol.SendFile{UploadID: "a", Folder: c.folder, Offset: int64(at), Data: want[at : at+size]}))
		at += size
		expectNoneShown(c)
	}
	allowed(t, c.Put(t.Context(), protocol.PutFile{UploadID: "a", Path: c.in("all"), Size: int64(len(want)), ModifiedAt: &then, Executable: true}))

	// Assert
	got, err := os.ReadFile(c.in("all"))
	if err != nil || !bytes.Equal(got, want) {
		t.Errorf("got %d bytes, %v", len(got), err)
	}
	info, err := os.Stat(c.in("all"))
	must(t, err)
	if !info.ModTime().Equal(then) || info.Mode().Perm()&0o500 != 0o500 {
		t.Errorf("got %v and %v", info.ModTime(), info.Mode())
	}
	expectOnly(t, c.folder, "all")
	expectOnly(t, c.files.claims)
}

func expectNoneShown(c copier) {
	c.t.Helper()
	found, refusal := c.files.Look(c.t.Context(), c.folder)
	allowed(c.t, refusal)
	if len(found.Entries) != 0 {
		c.t.Errorf("a file that hasn't arrived is shown: %+v", found.Entries)
	}
}

func TestAPieceOutOfPlaceIsRefused(t *testing.T) {
	c := newCopier(t)
	c.send("1234")
	other := t.TempDir()
	send := func(asked protocol.SendFile) *protocol.Error { return c.Send(t.Context(), asked) }
	put := func(id, path string, size int64) *protocol.Error {
		return c.Put(t.Context(), protocol.PutFile{UploadID: id, Path: path, Size: size})
	}
	tests := map[string]*protocol.Error{
		"a gap":                    send(protocol.SendFile{UploadID: "a", Folder: c.folder, Offset: 5}),
		"the same piece again":     send(protocol.SendFile{UploadID: "a", Folder: c.folder, Offset: 3}),
		"another folder":           send(protocol.SendFile{UploadID: "a", Folder: other, Offset: 4}),
		"one that never started":   send(protocol.SendFile{UploadID: "b", Folder: c.folder, Offset: 4}),
		"no ID":                    send(protocol.SendFile{Folder: c.folder}),
		"a relative folder":        send(protocol.SendFile{UploadID: "c", Folder: "shop"}),
		"too large a piece":        send(protocol.SendFile{UploadID: "c", Folder: c.folder, Data: make([]byte, sendAtMost+1)}),
		"putting part of a file":   put("a", c.in("a"), 5),
		"putting it elsewhere":     put("a", filepath.Join(other, "a"), 4),
		"putting it above":         put("a", c.folder+"/../a", 4),
		"putting it further down":  put("a", c.in("sub/a"), 4),
		"putting it on the folder": put("a", c.folder, 4),
		"putting it past a zero":   put("a", c.in("a\x00"), 4),
	}
	for name, refusal := range tests {
		t.Run(name, func(t *testing.T) { refused(t, refusal, protocol.CodeInvalidParams, "") })
	}
	refused(t, put("d", c.in("d"), 0), protocol.CodeNotFound, `{"kind":"upload"}`)
	refused(t, send(protocol.SendFile{UploadID: "e", Folder: c.in("gone")}), protocol.CodeNotFound, `{"kind":"path"}`)
	c.Leave()
	expectOnly(t, c.folder)
	expectOnly(t, other)
	expectOnly(t, c.files.claims)
}

func TestWhatIsThereIsReplacedOnlyAsItWasSeen(t *testing.T) {
	// Arrange
	c := newCopier(t)
	write(t, c.in("notes"), "theirs")
	seen := c.revision("notes")
	c.send("mine")

	// Act and assert
	refused(t, c.put("a", "notes", 4, protocol.Placing{}), protocol.CodeAlreadyExists, "")
	expectText(t, c.in("notes"), "theirs")
	time.Sleep(5 * time.Millisecond)
	write(t, c.in("notes"), "theirs, and newer")
	refused(t, c.put("a", "notes", 4, protocol.Placing{Replace: seen}), protocol.CodeOutOfDate, "")
	refused(t, c.put("a", "notes", 4, protocol.Placing{Replace: seen, Permanently: true}), protocol.CodeOutOfDate, "")
	expectText(t, c.in("notes"), "theirs, and newer")
	allowed(t, c.put("a", "notes", 4, protocol.Placing{Replace: c.revision("notes"), GroupID: "g"}))
	expectText(t, c.in("notes"), "mine")

	// Undoing puts it back.
	if undone := c.undo("g"); len(undone) != 1 || undone[0].Error != nil {
		t.Errorf("got %+v", undone)
	}
	expectText(t, c.in("notes"), "theirs, and newer")
	expectOnly(t, c.folder, "notes")
}

func TestReplacingWithoutATrashAsksFirst(t *testing.T) {
	// Arrange
	c := newCopier(t)
	c.files.trash = nil
	write(t, c.in("notes"), "theirs")
	write(t, c.in("folder/inside"), "theirs")
	c.send("mine")
	makeOver := func(how protocol.Placing) *protocol.Error {
		return c.files.Create(t.Context(), protocol.CreateFile{Placing: how, Path: c.in("folder"), Kind: "folder"})
	}

	// Act and assert
	refused(t, c.put("a", "notes", 4, protocol.Placing{Replace: c.revision("notes")}), protocol.CodeNoTrash, "")
	refused(t, makeOver(protocol.Placing{Replace: c.revision("folder")}), protocol.CodeNoTrash, "")
	refused(t, makeOver(protocol.Placing{Replace: c.revision("folder"), Permanently: true}), protocol.CodeNoTrash, "")
	refused(t, c.put("a", "folder", 4, protocol.Placing{Replace: c.revision("folder"), Permanently: true}), protocol.CodeNoTrash, "")
	expectText(t, c.in("notes"), "theirs")
	expectText(t, c.in("folder/inside"), "theirs")
	allowed(t, c.put("a", "notes", 4, protocol.Placing{Replace: c.revision("notes"), Permanently: true, GroupID: "g"}))
	expectText(t, c.in("notes"), "mine")
	_, refusal := c.files.UndoAdding(t.Context(), protocol.UndoAdding{GroupID: "g", Permanently: true})
	refused(t, refusal, protocol.CodeNotFound, `{"kind":"group"}`)
	expectOnly(t, c.folder, "folder", "notes")
}

func TestAFileWithUnsavedEditsIsNeverReplaced(t *testing.T) {
	// Arrange
	c := newCopier(t)
	c.files.withoutEdits = func(string, func() *protocol.Error) *protocol.Error { return protocol.HasUnsavedEdits() }
	write(t, c.in("notes"), "theirs")
	c.send("mine")

	// Act
	replacing := c.put("a", "notes", 4, protocol.Placing{Replace: c.revision("notes")})
	making := c.files.Create(t.Context(), protocol.CreateFile{Path: c.in("gone"), Kind: "folder"})

	// Assert
	refused(t, replacing, protocol.CodeHasUnsavedEdits, "")
	refused(t, making, protocol.CodeAlreadyExists, "")
	expectText(t, c.in("notes"), "theirs")
}

func TestAReplacedFileComesBackWhenItsPlaceCannotBeTaken(t *testing.T) {
	// Arrange
	c := newCopier(t)
	write(t, c.in("notes"), "theirs")

	// Act
	err := c.files.placeNow(c.in("nothing"), c.in("notes"), protocol.Placing{Replace: c.revision("notes")})

	// Assert
	if !errors.Is(err, os.ErrNotExist) {
		t.Errorf("got %v", err)
	}
	expectText(t, c.in("notes"), "theirs")
	expectOnly(t, c.trash)
}

func TestCopyingAFolderIntoItselfIsRefused(t *testing.T) {
	// Arrange
	c := newCopier(t)
	write(t, c.in("a/a/inside"), "kept")
	over := copying(c.in("a/a"), c.in("a"))
	over.Replace = c.revision("a")

	// Act and assert
	refused(t, c.files.Duplicate(t.Context(), over), protocol.CodeInvalidParams, "")
	refused(t, c.files.Duplicate(t.Context(), copying(c.in("a"), c.in("a/b"))), protocol.CodeInvalidParams, "")
	expectText(t, c.in("a/a/inside"), "kept")
}

// addFolder copies in a folder with a file, a link, and a folder in it, as a client does.
func (c copier) addFolder(how protocol.Placing) {
	c.t.Helper()
	group := protocol.Placing{GroupID: how.GroupID}
	allowed(c.t, c.files.Create(c.t.Context(), protocol.CreateFile{Placing: how, Path: c.in("shop"), Kind: "folder"}))
	allowed(c.t, c.files.Create(c.t.Context(), protocol.CreateFile{Placing: group, Path: c.in("shop/empty"), Kind: "folder"}))
	allowed(c.t, c.files.Create(c.t.Context(), protocol.CreateFile{Placing: group, Path: c.in("shop/link"), Kind: "link", Target: "../../nowhere"}))
	allowed(c.t, c.Send(c.t.Context(), protocol.SendFile{UploadID: "f", Folder: c.in("shop"), Data: []byte("new")}))
	allowed(c.t, c.put("f", "shop/file", 3, group))
}

func TestUndoingLeavesWhatHasChanged(t *testing.T) {
	tests := map[string]struct {
		change func(c copier)
		want   protocol.Code
	}{
		"nothing":                  {func(copier) {}, 0},
		"a file Finder leaves":     {func(c copier) { write(c.t, c.in("shop/.DS_Store"), "") }, 0},
		"a file that's written to": {func(c copier) { write(c.t, c.in("shop/file"), "changed") }, protocol.CodeOutOfDate},
		"a file that's added":      {func(c copier) { write(c.t, c.in("shop/empty/more"), "") }, protocol.CodeOutOfDate},
		"a file that's gone":       {func(c copier) { must(c.t, os.Remove(c.in("shop/file"))) }, protocol.CodeOutOfDate},
		"a folder that's added":    {func(c copier) { must(c.t, os.Mkdir(c.in("shop/more"), 0o700)) }, protocol.CodeOutOfDate},
		"a link that's another one": {func(c copier) {
			must(c.t, os.Remove(c.in("shop/link")))
			must(c.t, os.Symlink("file", c.in("shop/link")))
		}, protocol.CodeOutOfDate},
		"a trash that's emptied": {func(c copier) {
			entries, err := os.ReadDir(c.trash)
			must(c.t, err)
			must(c.t, os.RemoveAll(filepath.Join(c.trash, entries[0].Name())))
		}, protocol.CodeNotFound},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			// Arrange
			c := newCopier(t)
			write(t, c.in("shop/old"), "old")
			c.addFolder(protocol.Placing{Replace: c.revision("shop"), GroupID: "g"})
			test.change(c)

			// Act
			undone := c.undo("g")

			// Assert
			if len(undone) != 1 || undone[0].Path != c.in("shop") || (undone[0].Error == nil) != (test.want == 0) {
				t.Fatalf("got %+v", undone)
			}
			if test.want == 0 {
				expectOnly(t, c.in("shop"), "old")
				expectText(t, c.in("shop/old"), "old")
				return
			}
			if undone[0].Error.Code != test.want {
				t.Errorf("got %v", undone[0].Error)
			}
			if _, err := os.Lstat(c.in("shop/link")); err != nil {
				t.Errorf("what changed was undone: %v", err)
			}
		})
	}
}

func TestACopiedFolderIsUndoneWhole(t *testing.T) {
	// Arrange
	c := newCopier(t)
	write(t, c.in("from/a/b"), "b")
	asked := copying(c.in("from"), c.in("to"))
	asked.GroupID = "g"
	allowed(t, c.files.Duplicate(t.Context(), asked))
	expectText(t, c.in("to/a/b"), "b")

	// Act
	undone := c.undo("g")

	// Assert
	if len(undone) != 1 || undone[0].Error != nil {
		t.Errorf("got %+v", undone)
	}
	expectOnly(t, c.folder, "from")
}

func TestOnlyTheLastGroupsCanBeUndone(t *testing.T) {
	// Arrange
	c := newCopier(t)
	for i := range groupsAtMost + 1 {
		name := string(rune('a' + i))
		allowed(t, c.files.Create(t.Context(), protocol.CreateFile{Path: c.in(name), Kind: "file", Placing: protocol.Placing{GroupID: name}}))
	}

	// Act
	_, refusal := c.files.UndoAdding(t.Context(), protocol.UndoAdding{GroupID: "a"})

	// Assert
	refused(t, refusal, protocol.CodeNotFound, `{"kind":"group"}`)
	if undone := c.undo("b"); len(undone) != 1 || undone[0].Error != nil {
		t.Errorf("got %+v", undone)
	}
}

func TestWhatAKilledRunnerLeftIsDeleted(t *testing.T) {
	// Arrange. A damaged note names a file that isn't Transom's.
	c := newCopier(t)
	c.send("half")
	write(t, c.in("kept"), "kept")
	write(t, filepath.Join(c.files.claims, "damaged"), c.in("kept"))
	next := newFiles()
	next.claims = c.files.claims

	// Act
	next.Resume(t.Context())

	// Assert
	expectOnly(t, c.folder, "kept")
	expectOnly(t, c.files.claims)
}

func TestLookingSaysWhatIsThereAndFollowsNoLink(t *testing.T) {
	// Arrange
	c := newCopier(t)
	write(t, c.in("shop/file"), "12345")
	must(t, os.Chmod(c.in("shop/file"), 0o700)) //nolint:gosec // G302: that's what's looked at.
	must(t, os.Mkdir(c.in("shop/folder"), 0o700))
	must(t, os.Symlink("folder", c.in("shop/link")))
	must(t, os.Symlink("/nowhere/at/all", c.in("shop/wrong")))
	write(t, PartialIn(c.in("shop")), "half")

	// Act
	found, refusal := c.files.Look(t.Context(), c.in("shop"))
	_, gone := c.files.Look(t.Context(), c.in("gone"))

	// Assert
	allowed(t, refusal)
	refused(t, gone, protocol.CodeNotFound, `{"kind":"path"}`)
	if found.Kind != "folder" || len(found.Entries) != 4 {
		t.Fatalf("got %+v", found)
	}
	file, folder, link, wrong := found.Entries[0], found.Entries[1], found.Entries[2], found.Entries[3]
	if file.Kind != "file" || *file.Size != 5 || !file.Executable || file.ModifiedAt == nil {
		t.Errorf("got %+v", file)
	}
	if folder.Kind != "folder" || folder.Size != nil || link.Kind != "link" || link.Target != "folder" || wrong.Target != "/nowhere/at/all" {
		t.Errorf("got %+v, %+v, and %+v", folder, link, wrong)
	}
	read, refusal := c.files.Read(t.Context(), protocol.ReadFile{Path: c.in("shop/file"), Length: 5, Revision: file.Revision})
	allowed(t, refusal)
	if string(read.Data) != "12345" {
		t.Errorf("got %q", read.Data)
	}
}
