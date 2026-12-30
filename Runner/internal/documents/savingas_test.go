package documents

import (
	"os"
	"testing"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

func (d *device) saveAs(id string, version protocol.Version, path, replacing string) *protocol.Error {
	d.t.Helper()
	_, refusal := answered(d.t, func(a Answer[protocol.Empty]) {
		d.SaveAs(d.t.Context(), protocol.SaveDocumentAs{DocumentID: id, Version: version, Path: path, Replace: replacing}, a)
	})
	return refusal
}

func (d *device) saveAsRefused(want protocol.Code, id string, version protocol.Version, path, replacing string) {
	d.t.Helper()
	if refusal := d.saveAs(id, version, path, replacing); refusal == nil || refusal.Code != want {
		d.t.Fatalf("got %v, want %v", refusal, want)
	}
}

func TestSavingAsAnotherFileLeavesTheFirstAsItWasSaved(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	path, other := desk.write("notes.txt", "caf\xe9\r\n"), desk.path("new/other.txt")
	mac, laptop := newDevice(t, desk.store, "Mac"), newDevice(t, desk.store, "Laptop")
	id := mac.open(path).DocumentID
	laptop.open(path)
	edited := mac.edit(id, 1, put(0, "le "))

	// Act
	if refusal := mac.saveAs(id, edited.Version, other, ""); refusal != nil {
		t.Fatal(refusal)
	}

	// Assert
	desk.expect("notes.txt", "caf\xe9\r\n")
	desk.expect("new/other.txt", "le caf\xe9\r\n")
	for _, device := range []*device{mac, laptop} {
		changed := device.hears(func(c protocol.DocumentChanged) bool { return c.State.Path == other })
		if changed.DocumentID != id || changed.Version != edited.Version || changed.State.Unsaved || changed.State.File != "present" {
			t.Errorf("it heard %+v", changed)
		}
	}
	again := mac.open(path)
	if again.DocumentID == id || *again.Text.Text != "caf\u00e9\r\n" || again.State.Unsaved {
		t.Errorf("the first file has %+v", again)
	}

	// Act
	next := mac.edit(id, edited.Version, put(0, "un "))
	if refusal := mac.save(id, next.Version); refusal != nil {
		t.Fatal(refusal)
	}

	// Assert
	desk.expect("notes.txt", "caf\xe9\r\n")
	desk.expect("new/other.txt", "un le caf\xe9\r\n")
}

func TestADocumentSavedAsAnotherFileIsWatchedThere(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	mac := newDevice(t, desk.store, "Mac")
	opened := mac.open(desk.write("notes.txt", "one\n"))
	if refusal := mac.saveAs(opened.DocumentID, opened.Version, desk.path("other.txt"), ""); refusal != nil {
		t.Fatal(refusal)
	}

	// Act
	desk.write("notes.txt", "wrong\n")
	desk.write("other.txt", "one\ntwo\n")

	// Assert
	changed := mac.hears(func(c protocol.DocumentChanged) bool { return len(c.Changes) > 0 })
	if changed.DocumentID != opened.DocumentID || changed.Changes[0].Text != "two\n" {
		t.Errorf("it heard %+v", changed)
	}
}

func TestSavingAsAnotherFileOutlivesTheRunner(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	path, other := desk.write("notes.txt", "one\n"), desk.path("other.txt")
	mac := newDevice(t, desk.store, "Mac")
	id := mac.open(path).DocumentID
	edited := mac.edit(id, 1, put(3, "!"))
	if refusal := mac.saveAs(id, edited.Version, other, ""); refusal != nil {
		t.Fatal(refusal)
	}
	mac.edit(id, edited.Version, put(4, "?"))

	// Act
	next := newDevice(t, desk.killed(), "Mac")

	// Assert
	if found := next.open(other); found.DocumentID != id || *found.Text.Text != "one!?\n" || !found.State.Unsaved {
		t.Errorf("the new file has %+v", found)
	}
	if found := next.open(path); found.DocumentID == id || *found.Text.Text != "one\n" || found.State.Unsaved {
		t.Errorf("the first file has %+v", found)
	}
}

func TestSavingAsReplacesOnlyTheFileThatWasChosen(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	mac := newDevice(t, desk.store, "Mac")
	opened := mac.open(desk.write("notes.txt", "one\n"))
	id, other := opened.DocumentID, desk.write("other.sh", "two\n")
	must(t, os.Chmod(other, 0o700)) //nolint:gosec // G302: it's a script.
	before := mac.open(other)
	mac.saveAsRefused(protocol.CodeIsOpen, id, 1, other, revision(t, other))
	accepted(t, func(a Answer[protocol.Empty]) { mac.Close(before.DocumentID, a) })
	chosen := revision(t, other)

	// Act and assert
	mac.saveAsRefused(protocol.CodeAlreadyExists, id, 1, other, "")
	desk.write("other.sh", "three\n")
	mac.saveAsRefused(protocol.CodeOutOfDate, id, 1, other, chosen)
	desk.expect("other.sh", "three\n")
	if refusal := mac.saveAs(id, 1, other, revision(t, other)); refusal != nil {
		t.Fatal(refusal)
	}
	desk.expect("other.sh", "one\n")
	if info, err := os.Stat(other); err != nil || info.Mode().Perm() != 0o700 {
		t.Errorf("its mode is %v, %v", info.Mode(), err)
	}
	if found := mac.open(other); found.DocumentID != id {
		t.Error("the file has a document of its own")
	}
}

func TestSavingAsReplacesAFileWithSeveralNamesInPlace(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	mac := newDevice(t, desk.store, "Mac")
	id := mac.open(desk.write("notes.txt", "one\n")).DocumentID
	other := desk.write("other.txt", "something longer\n")
	must(t, os.Link(other, desk.path("same.txt")))

	// Act
	refusal := mac.saveAs(id, 1, other, revision(t, other))

	// Assert
	if refusal != nil {
		t.Fatal(refusal)
	}
	desk.expect("other.txt", "one\n")
	desk.expect("same.txt", "one\n")
}

func TestUnsavedEditsAreNeverReplacedBySavingAs(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	mac, laptop := newDevice(t, desk.store, "Mac"), newDevice(t, desk.store, "Laptop")
	id, other := mac.open(desk.write("notes.txt", "one\n")).DocumentID, desk.write("other.txt", "two\n")
	theirs := laptop.open(other)
	laptop.edit(theirs.DocumentID, 1, put(3, "!"))
	laptop.Leave()

	// Act
	mac.saveAsRefused(protocol.CodeIsOpen, id, 1, other, revision(t, other))
	was := revision(t, other)
	must(t, os.Remove(other))
	mac.saveAsRefused(protocol.CodeIsOpen, id, 1, other, was)

	// Assert
	if found := mac.open(other); *found.Text.Text != "two!\n" || !found.State.Unsaved {
		t.Errorf("the other file has %+v", found)
	}
}

func TestSavingAsIsRefusedWithTheDocumentAsItWas(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	path := desk.write("notes.txt", "caf\xe9\n")
	mac := newDevice(t, desk.store, "Mac")
	id := mac.open(path).DocumentID
	must(t, os.Mkdir(desk.path("locked"), 0o500))

	// Act and assert
	mac.saveAsRefused(protocol.CodeAlreadyExists, id, 1, path, "")
	mac.saveAsRefused(protocol.CodeUnreadable, id, 1, desk.path("locked"), "")
	mac.saveAsRefused(protocol.CodeInvalidParams, id, 1, "other.txt", "")
	mac.saveAsRefused(protocol.CodeWriteFailed, id, 1, desk.path("locked/other.txt"), "")
	edited := mac.edit(id, 1, put(0, "€"))
	mac.saveAsRefused(protocol.CodeOutOfDate, id, 1, desk.path("other.txt"), "")
	mac.saveAsRefused(protocol.CodeCannotEncode, id, edited.Version, desk.path("other.txt"), "")
	if _, err := os.Lstat(desk.path("other.txt")); err == nil {
		t.Error("it was written")
	}
	if found := mac.open(path); found.DocumentID != id || !found.State.Unsaved || *found.Text.Text != "€caf\u00e9\n" {
		t.Errorf("the document is %+v", found)
	}
}

func TestAChangeOfManyFilesIsNotUndoneInTheFileOneWasSavedAs(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	mac := newDevice(t, desk.store, "Mac")
	id := mac.open(desk.write("notes.txt", "one\n")).DocumentID
	made := mac.together("g_1", true, protocol.FileChanges{Path: desk.path("notes.txt"), DocumentID: id, Version: 1, Changes: []protocol.Change{put(3, "!")}})
	if refusal := mac.saveAs(id, made.Files[0].Version, desk.path("other.txt"), ""); refusal != nil {
		t.Fatal(refusal)
	}

	// Act
	_ = refused(t, protocol.CodeOutOfDate, func(a Answer[protocol.ChangeTogetherResult]) { mac.UndoTogether(t.Context(), "g_1", a) })

	// Assert
	desk.expect("other.txt", "one!\n")
}
