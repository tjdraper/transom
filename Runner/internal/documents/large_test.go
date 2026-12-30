package documents

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/rope"
	"github.com/tjdraper/transom/Runner/internal/textencoding"
)

func longLog() string {
	var text strings.Builder
	for i := range 60_000 {
		fmt.Fprintf(&text, "line %d of a log, with a caf\u00e9 in it\n", i)
	}
	return text.String()
}

func (d *desk) copies() int {
	d.t.Helper()
	d.store.keeping.Lock()
	defer d.store.keeping.Unlock()
	entries, err := os.ReadDir(filepath.Join(d.data, "texts"))
	if err != nil && !os.IsNotExist(err) {
		d.t.Fatal(err)
	}
	return len(entries)
}

func (d *desk) journalSize() int64 {
	d.t.Helper()
	info, err := os.Stat(filepath.Join(d.data, "documents.journal"))
	must(d.t, err)
	return info.Size()
}

func (d *device) reads(opened protocol.OpenDocumentResult) string {
	d.t.Helper()
	text := *opened.Text.Text
	for int64(len(text)) < opened.Size {
		at := protocol.ByteOffset(len(text))
		piece, refusal := d.Read(protocol.ReadDocument{
			DocumentID: opened.DocumentID, Version: opened.Version, Offset: &at, Length: 1 << 20,
		})
		if refusal != nil {
			d.t.Fatal(refusal)
		}
		text += piece.Text
	}
	return text
}

func TestAnEditOfALargeFileWritesOnlyWhatChanged(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	text := longLog()
	path := desk.write("server.log", text)
	mac := newDevice(t, desk.store, "Mac")
	opened := mac.open(path)
	version := mac.edit(opened.DocumentID, opened.Version, put(5, "!")).Version
	before, copies := desk.journalSize(), desk.copies()

	// Act
	for range 100 {
		version = mac.edit(opened.DocumentID, version, put(5, "?")).Version
	}
	written := desk.journalSize() - before
	kept := newDevice(t, desk.killed(), "iPad")
	again := kept.open(path)
	refusal := mac.save(opened.DocumentID, version)

	// Assert
	want := text[:5] + strings.Repeat("?", 100) + "!" + text[5:]
	if before > 10_000 || written > 100_000 || copies != 1 || desk.copies() != 1 {
		t.Errorf("the journal had %d bytes, 100 edits wrote %d more, and there were %d copies, then %d", before, written, copies, desk.copies())
	}
	if kept.reads(again) != want || !again.State.Unsaved {
		t.Error("another runner has another text")
	}
	if refusal != nil {
		t.Fatal(refusal)
	}
	desk.expectSame("server.log", want)
	accepted(t, func(a Answer[protocol.Empty]) { mac.Close(opened.DocumentID, a) })
	desk.store.late.Wait()
	if desk.copies() != 0 {
		t.Error("the copy is still there after the file was closed")
	}
}

func (d *desk) expectSame(name, want string) {
	d.t.Helper()
	got, err := os.ReadFile(d.path(name))
	must(d.t, err)
	if string(got) != want {
		d.t.Errorf("%s has another %d bytes, not the %d it should", name, len(got), len(want))
	}
}

func TestUnsavedEditsOfALargeFileOutliveTheFile(t *testing.T) {
	text := longLog()
	for _, encoding := range []string{textencoding.UTF8, textencoding.UTF8WithBOM, textencoding.UTF16LE, textencoding.UTF16BE, textencoding.Latin1} {
		t.Run(encoding, func(t *testing.T) {
			t.Parallel()
			// Arrange
			desk := newDesk(t)
			data, _, _ := textencoding.Encode(rope.New(text), encoding)
			path := desk.write("server.log", data.String())
			mac := newDevice(t, desk.store, "Mac")
			opened := mac.open(path)
			mac.edit(opened.DocumentID, opened.Version, put(len(text), "the end"))

			// Act
			must(t, os.WriteFile(path, []byte("written over\n"), 0o600))
			store := desk.killed()
			must(t, os.Remove(path))

			// Assert
			if got := store.byID[opened.DocumentID].image; got.Text.String() != text+"the end" || got.Encoding != encoding {
				t.Errorf("%d bytes in %s were kept", got.Text.Size(), got.Encoding)
			}
		})
	}
}

// The clients that have it open give back what they have, once they see that the runner lost it.
func TestADocumentWhoseCopyIsGoneIsForgotten(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	path := desk.write("server.log", longLog())
	mac := newDevice(t, desk.store, "Mac")
	opened := mac.open(path)
	mac.edit(opened.DocumentID, opened.Version, put(0, "mine"))
	desk.store.keeping.Lock()
	entries, err := os.ReadDir(filepath.Join(desk.data, "texts"))
	must(t, err)
	must(t, os.Truncate(filepath.Join(desk.data, "texts", entries[0].Name()), 100))
	desk.store.keeping.Unlock()

	// Act
	store := desk.killed()

	// Assert
	if again := newDevice(t, store, "iPad").open(path); again.DocumentID == opened.DocumentID || again.State.Unsaved {
		t.Errorf("got %+v", again.State)
	}
	if aside, _ := filepath.Glob(filepath.Join(store.folder, "documents.journal.damaged-*")); len(aside) != 1 {
		t.Error("the journal wasn't copied aside")
	}
}

func TestAnEditIsRefusedWhenItsTextCannotBeCopied(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	path := desk.write("server.log", longLog())
	mac := newDevice(t, desk.store, "Mac")
	opened := mac.open(path)
	must(t, os.WriteFile(filepath.Join(desk.data, "texts"), nil, 0o600))
	edit := protocol.EditDocument{DocumentID: opened.DocumentID, Version: opened.Version, EditID: "e_kept", Changes: []protocol.Change{put(0, "x")}}

	// Act
	_ = refused(t, protocol.CodeWriteFailed, func(a Answer[protocol.EditDocumentResult]) { mac.Edit(edit, a) })
	must(t, os.Remove(filepath.Join(desk.data, "texts")))
	edited := accepted(t, func(a Answer[protocol.EditDocumentResult]) { mac.Edit(edit, a) })

	// Assert
	if edited.Version != opened.Version+1 {
		t.Errorf("the edit made version %d", edited.Version)
	}
}

func TestAFileThatIsTooLargeIsRefusedWithTheNumbers(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	path := desk.write("server.log", longLog())
	info, err := os.Stat(path)
	must(t, err)
	mac := newDevice(t, desk.store, "Mac")
	ask := func(largest int64) map[string]any {
		refusal := refused(t, protocol.CodeUnreadable, func(a Answer[protocol.OpenDocumentResult]) {
			mac.Open(t.Context(), protocol.OpenDocument{Path: path, Largest: largest}, a)
		})
		var data map[string]any
		must(t, json.Unmarshal(refusal.Data, &data))
		return data
	}

	// Act
	overAsked := ask(info.Size() - 1)
	desk.store.memory = 1 << 20
	overMemory := ask(0)
	desk.store.memory = 1 << 40
	accepted(t, func(a Answer[protocol.OpenDocumentResult]) {
		mac.Open(t.Context(), protocol.OpenDocument{Path: path, Largest: info.Size()}, a)
	})
	whileOpen := ask(info.Size() - 1)

	// Assert
	size := float64(info.Size())
	if overAsked["reason"] != "overLargest" || overAsked["size"] != size || whileOpen["reason"] != "overLargest" {
		t.Errorf("over what was asked for, it got %v, and %v when it's open", overAsked, whileOpen)
	}
	if overMemory["reason"] != "tooLarge" || overMemory["size"] != size || overMemory["largest"] != float64(smallAtMost) {
		t.Errorf("over the computer's memory, it got %v", overMemory)
	}
}

func TestALineCanBeReadFirst(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	text := longLog()
	mac := newDevice(t, desk.store, "Mac")
	opened := mac.open(desk.write("server.log", text))
	read := func(line int64, offset *protocol.ByteOffset) (protocol.ReadDocumentResult, *protocol.Error) {
		return mac.Read(protocol.ReadDocument{DocumentID: opened.DocumentID, Version: opened.Version, Line: &line, Offset: offset, Length: 100})
	}

	// Act
	piece, refusal := read(50_000, nil)
	_, past := read(opened.Lines, nil)
	_, both := read(1, new(protocol.ByteOffset))

	// Assert
	at := strings.Index(text, "line 50000 ")
	if refusal != nil || int(piece.Offset) != at || piece.Line != 50_000 || piece.Text != text[at:at+100] {
		t.Errorf("got %+v, %v", piece, refusal)
	}
	if past == nil || both == nil {
		t.Errorf("a line past the end got %v, and a line and an offset %v", past, both)
	}
}

func TestAClientThatOnlyKnowsTheVersionGoesOnFromIt(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	path := desk.write("server.log", longLog())
	mac := newDevice(t, desk.store, "Mac")
	opened := mac.open(path)
	size, wrong := opened.Size, opened.Size+1
	mac.edit(opened.DocumentID, opened.Version, put(0, "x"))
	open := func(have protocol.Have) protocol.OpenDocumentResult {
		return accepted(t, func(a Answer[protocol.OpenDocumentResult]) {
			newDevice(t, desk.store, "iPad").Open(t.Context(), protocol.OpenDocument{Path: path, Have: &have}, a)
		})
	}

	// Act
	known := open(protocol.Have{DocumentID: opened.DocumentID, Version: opened.Version, Size: &size})
	other := open(protocol.Have{DocumentID: opened.DocumentID, Version: opened.Version, Size: &wrong})

	// Assert
	if known.From == nil || *known.From != opened.Version || known.DocumentID != opened.DocumentID {
		t.Errorf("a version the runner has got %+v", known.From)
	}
	if other.From != nil || other.DocumentID == opened.DocumentID {
		t.Errorf("a version of another size got %+v", other.From)
	}
}

// An edit that was on its way when both were killed is made to a version that has to be the same text still.
func TestALargeFileThatDidNotChangeKeepsItsVersion(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	path := desk.write("server.log", longLog())
	mac := newDevice(t, desk.store, "Mac")
	opened := mac.open(path)
	edited := mac.edit(opened.DocumentID, opened.Version, put(0, "saved "))
	if refusal := mac.save(opened.DocumentID, edited.Version); refusal != nil {
		t.Fatal(refusal)
	}
	size := opened.Size + 6
	have := &protocol.Have{DocumentID: opened.DocumentID, Version: edited.Version, Size: &size}
	open := func(store *Store) protocol.OpenDocumentResult {
		return accepted(t, func(a Answer[protocol.OpenDocumentResult]) {
			newDevice(t, store, "Mac").Open(t.Context(), protocol.OpenDocument{Path: path, Have: have}, a)
		})
	}

	// Act
	unchanged := open(desk.killed())
	must(t, os.WriteFile(path, []byte(strings.Repeat("y", int(size))), 0o600))
	changed := open(desk.killed())

	// Assert
	if unchanged.From == nil || *unchanged.From != edited.Version || unchanged.Version != edited.Version {
		t.Errorf("the unchanged file has version %d, from %v", unchanged.Version, unchanged.From)
	}
	if changed.From != nil || changed.Version == edited.Version {
		t.Errorf("the changed file has version %d, from %v", changed.Version, changed.From)
	}
}

// Another program can delete the file, or write another with the same name, before the first edit.
func TestTheFirstEditKeepsTheTextItWasMadeTo(t *testing.T) {
	text := longLog()
	for name, meanwhile := range map[string]func(path string) error{
		"deleted":  os.Remove,
		"replaced": func(path string) error { return os.WriteFile(path, []byte(strings.Repeat("z", len(text))), 0o600) },
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			// Arrange
			desk := newDesk(t)
			path := desk.write("server.log", text)
			mac := newDevice(t, desk.store, "Mac")
			opened := mac.open(path)
			document := desk.store.byID[opened.DocumentID]
			document.mu.Lock()
			next := document.image.draft()
			must(t, next.advance(next.Highest+1, []protocol.Change{put(0, "mine")}, mac.device()))
			must(t, meanwhile(path))

			// Act
			refusal := desk.store.keep(document, next)
			document.mu.Unlock()

			// Assert
			if refusal != nil {
				t.Fatal(refusal)
			}
			if kept := desk.killed().byID[opened.DocumentID].image; kept.Text.String() != "mine"+text || kept.Base.String() != text {
				t.Errorf("%d bytes were kept, made to %d", kept.Text.Size(), kept.Base.Size())
			}
		})
	}
}
