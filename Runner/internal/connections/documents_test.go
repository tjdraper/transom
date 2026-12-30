package connections

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

func (a *asking) openedFile(path string) protocol.OpenDocumentResult {
	a.t.Helper()
	return asked[protocol.OpenDocumentResult](a, "document/open", protocol.OpenDocument{Path: path})
}

func (a *asking) typed(id string, version protocol.Version, text string) {
	a.t.Helper()
	a.next++
	asked[protocol.EditDocumentResult](a, "document/edit", protocol.EditDocument{
		DocumentID: id, Version: version, EditID: fmt.Sprintf("e_%d", a.next), Changes: []protocol.Change{{Text: text}},
	})
}

func refusedWith(t *testing.T, client *asking, want protocol.Code, method string, params any) {
	t.Helper()
	if _, refusal := ask[json.RawMessage](client, method, params); refusal == nil || refusal.Code != want {
		t.Errorf("%s got %v, want %v", method, refusal, want)
	}
}

func TestNothingLosesAFilesUnsavedEdits(t *testing.T) {
	// Arrange
	client := start(t, nil).asking(t)
	folder := folderOf(t)
	path := filepath.Join(folder, "notes.txt")
	write(t, path, "one\n")
	project := client.opened(folder)
	id := client.openedFile(path).DocumentID
	client.typed(id, 1, "x")

	// Act
	must(t, os.Remove(path))
	hear(client, "document/changed", func(c protocol.DocumentChanged) bool { return c.State.File == "missing" })

	// Assert
	refusedWith(t, client, protocol.CodeHasUnsavedEdits, "projects/remove", protocol.ProjectID{ProjectID: project.ProjectID})
	refusedWith(t, client, protocol.CodeAlreadyExists, "files/create", protocol.CreateFile{Path: path, Kind: "file"})
	other := filepath.Join(folder, "other.txt")
	write(t, other, "")
	refusedWith(t, client, protocol.CodeAlreadyExists, "files/duplicate", protocol.FromTo{From: other, To: path})
	refusedWith(t, client, protocol.CodeAlreadyExists, "files/move", protocol.FromTo{From: other, To: path})
}

func TestEveryoneConcernedHearsWhichFilesHaveUnsavedEdits(t *testing.T) {
	// Arrange
	server := start(t, nil)
	mac, ipad := server.asking(t), server.asking(t)
	folder := folderOf(t)
	inside, outside := filepath.Join(folder, "shop", "a.txt"), filepath.Join(folder, "b.txt")
	write(t, inside, "one\n")
	write(t, outside, "one\n")
	project := mac.opened(filepath.Dir(inside)).ProjectID

	// Act
	id := mac.openedFile(inside).DocumentID
	mac.typed(id, 1, "x")
	mac.typed(mac.openedFile(outside).DocumentID, 1, "x")

	// Assert
	hear(mac, "documents/unsaved", func(u protocol.UnsavedDocuments) bool {
		return u.ProjectID != nil && *u.ProjectID == project && len(u.Documents) == 1 && u.Documents[0].Path == inside
	})
	hear(ipad, "documents/unsaved", func(u protocol.UnsavedDocuments) bool {
		return u.ProjectID == nil && len(u.Documents) == 1 && u.Documents[0].Path == outside
	})
	opened := asked[protocol.OpenProjectResult](ipad, "projects/open", protocol.ProjectID{ProjectID: project})
	if len(opened.Unsaved) != 1 || opened.Unsaved[0].DocumentID != id {
		t.Errorf("opening the project gave %+v", opened.Unsaved)
	}
	asked[protocol.SaveDocumentsResult](mac, "documents/save", protocol.SaveDocuments{Documents: []protocol.DocumentVersion{{DocumentID: id, Version: 2}}})
	hear(ipad, "documents/unsaved", func(u protocol.UnsavedDocuments) bool { return u.ProjectID != nil && len(u.Documents) == 0 })
}

func TestRequestsAboutOneDocumentAreAnsweredInOrder(t *testing.T) {
	// Arrange
	client := start(t, nil).asking(t)
	path := filepath.Join(folderOf(t), "notes.txt")
	write(t, path, "one\n")
	id := client.openedFile(path).DocumentID
	send := func(number int64, method string, params any) {
		encoded, err := json.Marshal(params)
		must(t, err)
		body, err := json.Marshal(protocol.Envelope{JSONRPC: "2.0", ID: &number, Method: method, Params: encoded})
		must(t, err)
		client.send(string(body))
	}

	// Act
	const count = 60
	for i := range int64(count) {
		send(100+2*i, "document/edit", protocol.EditDocument{
			DocumentID: id, Version: protocol.Version(i + 1), EditID: fmt.Sprintf("e_%d", i), Changes: []protocol.Change{{Text: "x"}},
		})
		send(101+2*i, "document/read", protocol.ReadDocument{DocumentID: id, Version: protocol.Version(i + 2), Offset: new(protocol.ByteOffset), Length: 100})
	}
	send(1000, "document/close", protocol.DocumentID{DocumentID: id})
	send(1001, "document/open", protocol.OpenDocument{Path: path, Have: &protocol.Have{DocumentID: id, Version: 1, Hash: "-"}})

	// Assert
	want := int64(100)
	for want != 1002 {
		answer := client.receive()
		if answer.ID == nil {
			continue
		}
		if *answer.ID != want || answer.IsRefused() {
			t.Fatalf("got the answer to %d, %v, want %d", *answer.ID, answer.Error, want)
		}
		if want++; want == 100+2*count {
			want = 1000
		}
	}
}

func TestAChangeByAnotherProgramReachesAnOpenFileSoon(t *testing.T) {
	// Arrange
	client := start(t, nil).asking(t)
	path := filepath.Join(folderOf(t), "node_modules", "notes.txt")
	write(t, path, "one\n")
	client.openedFile(path)
	time.Sleep(soon) // The file has to be quiet, as one on a person's disk is.
	for i := range 3 {
		// Act
		write(t, path, fmt.Sprintf("%d\n", i))
		started := time.Now()
		hear(client, "document/changed", func(c protocol.DocumentChanged) bool { return len(c.Changes) > 0 })

		// Assert
		if took := time.Since(started); took > soon {
			t.Errorf("it took %v", took)
		}
		time.Sleep(soon)
	}
}
