package connections

import (
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

func namesIn(t *testing.T, folder string) []string {
	t.Helper()
	entries, err := os.ReadDir(folder)
	must(t, err)
	var found []string
	for _, entry := range entries {
		found = append(found, entry.Name())
	}
	return found
}

func TestAConnectionLostHalfwayLeavesNothingHalfWritten(t *testing.T) {
	// Arrange
	server := start(t, nil)
	folder := folderOf(t)
	client, other := server.asking(t), server.asking(t)
	send := protocol.SendFile{UploadID: "a", Folder: folder, Data: []byte("whole")}
	asked[protocol.Empty](client, "files/send", send)
	asked[protocol.Empty](client, "files/put", protocol.PutFile{UploadID: "a", Path: filepath.Join(folder, "done"), Size: 5})
	asked[protocol.Empty](client, "files/send", send)
	if len(namesIn(t, folder)) != 2 {
		t.Fatalf("got %q", namesIn(t, folder))
	}
	// Another client's ID is its own.
	refusedWith(t, other, protocol.CodeNotFound, "files/put", protocol.PutFile{UploadID: "a", Path: filepath.Join(folder, "b"), Size: 5})

	// Act
	must(t, client.conn.Close())

	// Assert
	for giveUp := time.Now().Add(10 * time.Second); len(namesIn(t, folder)) != 1; time.Sleep(time.Millisecond) {
		if time.Now().After(giveUp) {
			t.Fatalf("got %q", namesIn(t, folder))
		}
	}
	got, err := os.ReadFile(filepath.Join(folder, "done")) //nolint:gosec // G304: the test's own.
	if err != nil || string(got) != "whole" {
		t.Errorf("got %q, %v", got, err)
	}
}

func TestReplacingAnOpenFileGivesItsTabTheNewText(t *testing.T) {
	// Arrange
	client := start(t, nil).asking(t)
	folder := folderOf(t)
	path := filepath.Join(folder, "notes.txt")
	write(t, path, "one\n")
	client.opened(folder)
	opened := client.openedFile(path)
	replace := func() protocol.PutFile {
		found := asked[protocol.LookResult](client, "files/look", protocol.Path{Path: path})
		return protocol.PutFile{
			UploadID: "a", Path: path, Size: 4, Placing: protocol.Placing{Replace: found.Revision, Permanently: true},
		}
	}
	asked[protocol.Empty](client, "files/send", protocol.SendFile{UploadID: "a", Folder: folder, Data: []byte("two\n")})

	// Act and assert. Its edits come first.
	client.typed(opened.DocumentID)
	found := asked[protocol.LookResult](client, "files/look", protocol.Path{Path: folder})
	if !found.Unsaved {
		t.Error("the folder doesn't say it has a file with unsaved edits")
	}
	refusedWith(t, client, protocol.CodeHasUnsavedEdits, "files/put", replace())
	reverted := asked[protocol.EditDocumentResult](client, "document/revert", protocol.DocumentVersion{DocumentID: opened.DocumentID, Version: 2})
	if reverted.State.Unsaved {
		t.Fatal("the edits are still there")
	}
	asked[protocol.Empty](client, "files/put", replace())
	changed := hear(client, "document/changed", func(c protocol.DocumentChanged) bool { return c.By.Kind == "file" })
	if changed.State.Path != path || changed.State.File != "present" || changed.State.Unsaved {
		t.Errorf("got %+v", changed.State)
	}
}
