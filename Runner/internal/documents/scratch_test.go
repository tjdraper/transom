package documents

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

func (d *device) makeScratch() string {
	d.t.Helper()
	return accepted(d.t, func(a Answer[protocol.Path]) { d.MakeScratch(d.t.Context(), a) }).Path
}

func (d *device) closes(id string) {
	d.t.Helper()
	accepted(d.t, func(a Answer[protocol.Empty]) { d.Close(id, a) })
}

func scratches(store *Store) []protocol.UnsavedDocument {
	return store.UnsavedAndScratch(func(string) bool { return false })
}

func TestAScratchFileOutlivesTheRunnerAndIsNeverOnDisk(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	mac := newDevice(t, desk.store, "Mac")
	path := mac.makeScratch()
	opened := mac.open(path)
	if opened.State.File != "scratch" || !opened.State.Unsaved || *opened.Text.Text != "" {
		t.Errorf("a new one has %+v", opened)
	}
	edited := mac.edit(opened.DocumentID, opened.Version, put(0, "caf\u00e9\r\n\x00"))

	// Act
	refusal := mac.save(opened.DocumentID, edited.Version)
	store := desk.killed()
	found := newDevice(t, store, "Mac").open(path)

	// Assert
	if refusal == nil || refusal.Code != protocol.CodeIsScratch {
		t.Errorf("saving it gave %v", refusal)
	}
	if *found.Text.Text != "caf\u00e9\r\n\x00" || found.DocumentID != opened.DocumentID || found.State.File != "scratch" {
		t.Errorf("afterwards it has %+v", found)
	}
	if listed := scratches(store); len(listed) != 1 || !listed[0].Scratch || listed[0].Path != path {
		t.Errorf("the list has %+v", listed)
	}
	if _, err := os.Lstat(filepath.Dir(path)); !os.IsNotExist(err) {
		t.Errorf("something is on disk: %v", err)
	}
}

func TestAnEmptyScratchFileGoesAwayOnlyOnceEveryoneHasClosedIt(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	mac, laptop := newDevice(t, desk.store, "Mac"), newDevice(t, desk.store, "Laptop")
	path := mac.makeScratch()
	id := mac.open(path).DocumentID
	laptop.open(path)

	// Act and assert
	mac.closes(id)
	if len(scratches(desk.store)) != 1 {
		t.Error("it went away while it was open")
	}
	laptop.Leave()
	if len(scratches(desk.store)) != 1 {
		t.Error("it went away with a connection")
	}
	mac.open(path)
	mac.closes(id)
	if len(scratches(desk.store)) != 0 || len(scratches(desk.killed())) != 0 {
		t.Error("it's still there")
	}
	_ = refused(t, protocol.CodeNotFound, func(a Answer[protocol.OpenDocumentResult]) {
		mac.Open(t.Context(), protocol.OpenDocument{Path: path}, a)
	})
}

func TestAScratchFileWithTextStaysWhenItIsClosed(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	mac := newDevice(t, desk.store, "Mac")
	path := mac.makeScratch()
	opened := mac.open(path)
	mac.edit(opened.DocumentID, opened.Version, put(0, "milk\n"))

	// Act
	mac.closes(opened.DocumentID)
	next := mac.makeScratch()

	// Assert
	if next == path {
		t.Error("another has its name")
	}
	if found := mac.open(path); *found.Text.Text != "milk\n" {
		t.Errorf("it has %q", *found.Text.Text)
	}
}

func TestAScratchFileIsDeletedOnlyAsItWasSeen(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	mac, laptop := newDevice(t, desk.store, "Mac"), newDevice(t, desk.store, "Laptop")
	file := mac.open(desk.write("notes.txt", "one\n"))
	opened := mac.open(mac.makeScratch())
	id := opened.DocumentID
	seen := mac.edit(id, opened.Version, put(0, "milk\n"))
	remove := func(id string, version protocol.Version) *protocol.Error {
		_, refusal := answered(t, func(a Answer[protocol.Empty]) {
			mac.DeleteScratch(protocol.DeleteScratch{DocumentID: id, Version: version}, a)
		})
		return refusal
	}
	expect := func(refusal *protocol.Error, want protocol.Code) {
		t.Helper()
		if refusal == nil || refusal.Code != want {
			t.Errorf("got %v, want %v", refusal, want)
		}
	}

	// Act and assert
	expect(remove(file.DocumentID, file.Version), protocol.CodeInvalidParams)
	expect(remove(id, seen.Version), protocol.CodeIsOpen)
	mac.closes(id)
	laptop.open(opened.State.Path)
	edited := laptop.edit(id, seen.Version, put(5, "eggs\n"))
	laptop.closes(id)
	expect(remove(id, seen.Version), protocol.CodeOutOfDate)
	if refusal := remove(id, edited.Version); refusal != nil {
		t.Error(refusal)
	}
	if len(scratches(desk.store)) != 0 || len(scratches(desk.killed())) != 0 {
		t.Error("it's still there")
	}
}

func TestAScratchFileSavedAsAFileIsAnOrdinaryOne(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	mac := newDevice(t, desk.store, "Mac")
	opened := mac.open(mac.makeScratch())
	edited := mac.edit(opened.DocumentID, opened.Version, put(0, "milk\r\neggs"))

	// Act
	refusal := mac.saveAs(opened.DocumentID, edited.Version, desk.path("todo.txt"), "")

	// Assert
	if refusal != nil {
		t.Fatal(refusal)
	}
	desk.expect("todo.txt", "milk\r\neggs")
	changed := mac.hears(func(c protocol.DocumentChanged) bool { return c.State.Path == desk.path("todo.txt") })
	if changed.State.File != "present" || changed.State.Unsaved || len(scratches(desk.store)) != 0 {
		t.Errorf("it heard %+v", changed)
	}

	// Act
	desk.write("todo.txt", "milk\r\neggs\r\ntea\r\n")

	// Assert
	mac.hears(func(c protocol.DocumentChanged) bool {
		return len(c.Changes) > 0 && strings.Contains(c.Changes[0].Text, "tea")
	})
}

func TestNothingIsSavedWhereScratchFilesAre(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	mac := newDevice(t, desk.store, "Mac")
	opened := mac.open(desk.write("notes.txt", "one\n"))
	path := mac.makeScratch()

	// Act and assert
	mac.saveAsRefused(protocol.CodeInvalidParams, opened.DocumentID, opened.Version, path+"0", "")
}

func TestAScratchFileTheRunnerLostIsGivenBack(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	path := newDevice(t, desk.store, "Mac").makeScratch()
	// The runner has the same folder, and nothing of what was in it.
	must(t, desk.store.Close())
	must(t, os.Remove(filepath.Join(desk.data, "documents.journal")))
	store := desk.load(desk.data)
	mac := newDevice(t, store, "Mac")

	// Act
	opened := accepted(t, func(a Answer[protocol.OpenDocumentResult]) {
		mac.Open(t.Context(), protocol.OpenDocument{
			Path: path, Have: &protocol.Have{DocumentID: "doc_lost", Version: 2, Hash: "n4bQ"},
		}, a)
	})
	accepted(t, func(a Answer[protocol.UploadDocumentResult]) {
		mac.Upload(protocol.UploadDocument{DocumentID: opened.DocumentID, Text: "milk\n", Done: true, Keep: true, Unsaved: true}, a)
	})

	// Assert
	found := newDevice(t, store, "Laptop").open(path)
	if *found.Text.Text != "milk\n" || found.State.File != "scratch" || !found.State.Unsaved || len(scratches(store)) != 1 {
		t.Errorf("it has %+v", found)
	}
}
