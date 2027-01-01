package documents

import (
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"log/slog"
	"math/rand/v2"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/files"
	"github.com/tjdraper/transom/Runner/internal/journal"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/rope"
	"github.com/tjdraper/transom/Runner/internal/saving"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

func must(t *testing.T, err error) {
	t.Helper()
	if err != nil {
		t.Fatal(err)
	}
}

// desk is a runner's documents, and a folder of files.
type desk struct {
	t      *testing.T
	data   string
	folder string
	store  *Store
	// small is how large a small document is, or 0 for the usual.
	small int64
}

func newDesk(t *testing.T) *desk {
	t.Helper()
	return newDeskOf(t, 0)
}

// newDeskOf is for keeping short texts as large ones are.
func newDeskOf(t *testing.T, small int64) *desk {
	t.Helper()
	folder, err := filepath.EvalSymlinks(t.TempDir())
	must(t, err)
	d := &desk{t: t, data: t.TempDir(), folder: folder, small: small}
	d.store = d.load(d.data)
	return d
}

func (d *desk) load(data string) *Store {
	d.t.Helper()
	store, err := Load(Options{
		DataFolder: data, Access: access.New("/home/sam"), Watcher: watching.New(), Log: slog.New(slog.DiscardHandler), Name: "Desk", SmallAtMost: d.small,
	})
	must(d.t, err)
	d.t.Cleanup(func() { _ = store.Close() })
	return store
}

// killed is what another runner finds after this one is killed.
func (d *desk) killed() *Store {
	d.t.Helper()
	data := d.t.TempDir()
	// The disk is as it is at one moment.
	d.store.keeping.Lock()
	err := os.CopyFS(data, os.DirFS(d.data))
	d.store.keeping.Unlock()
	must(d.t, err)
	return d.load(data)
}

// journaled reads a document's image from the journal, as it is now.
func (d *desk) journaled(id string) image {
	d.t.Helper()
	body, err := os.ReadFile(filepath.Join(d.data, "documents.journal"))
	must(d.t, err)
	path := filepath.Join(d.t.TempDir(), "documents.journal")
	must(d.t, os.WriteFile(path, body, 0o600)) //nolint:gosec // G703: the same.
	replayed := &Store{folder: d.data}
	histories := map[string]history{}
	opened, isDamaged, err := journal.Open(path, func(body []byte) error { return replayed.take(histories, body) })
	must(d.t, err)
	must(d.t, opened.Close())
	if isDamaged {
		d.t.Fatal("the journal is damaged")
	}
	image, err := replayed.restored(histories[id])
	must(d.t, err)
	return image
}

func (d *desk) path(name string) string {
	return filepath.Join(d.folder, name)
}

func (d *desk) write(name, text string) string {
	d.t.Helper()
	must(d.t, os.MkdirAll(filepath.Dir(d.path(name)), 0o700))
	must(d.t, os.WriteFile(d.path(name), []byte(text), 0o600))
	return d.path(name)
}

func (d *desk) expect(name, want string) {
	d.t.Helper()
	got, err := os.ReadFile(d.path(name))
	if err != nil || string(got) != want {
		d.t.Errorf("%s has %q, %v, not %q", name, got, err, want)
	}
}

// device is one client, and what it was told.
type device struct {
	*Client

	t    *testing.T
	told chan protocol.DocumentChanged
}

func newDevice(t *testing.T, store *Store, name string) *device {
	t.Helper()
	d := &device{t: t, told: make(chan protocol.DocumentChanged, 1000)}
	d.Client = store.NewClient(name, false, func(_ string, params any) {
		if changed, ok := params.(protocol.DocumentChanged); ok {
			d.told <- changed
		}
	})
	t.Cleanup(d.Leave)
	return d
}

func (d *device) hears(isWanted func(protocol.DocumentChanged) bool) protocol.DocumentChanged {
	d.t.Helper()
	for giveUp := time.After(5 * time.Second); ; {
		select {
		case changed := <-d.told:
			if isWanted(changed) {
				return changed
			}
		case <-giveUp:
			d.t.Fatal("it heard nothing of it")
		}
	}
}

func answered[Result any](t *testing.T, ask func(Answer[Result])) (result Result, refusal *protocol.Error) {
	t.Helper()
	count := 0
	ask(func(given Result, refused *protocol.Error) { result, refusal, count = given, refused, count+1 })
	if count != 1 {
		t.Fatalf("it was answered %d times", count)
	}
	return result, refusal
}

func accepted[Result any](t *testing.T, ask func(Answer[Result])) Result {
	t.Helper()
	result, refusal := answered(t, ask)
	if refusal != nil {
		t.Fatalf("it was refused: %v %s", refusal, refusal.Data)
	}
	return result
}

func refused[Result any](t *testing.T, want protocol.Code, ask func(Answer[Result])) *protocol.Error {
	t.Helper()
	_, refusal := answered(t, ask)
	if refusal == nil || refusal.Code != want {
		t.Fatalf("got %v, want %v", refusal, want)
	}
	return refusal
}

func (d *device) open(path string) protocol.OpenDocumentResult {
	d.t.Helper()
	return accepted(d.t, func(a Answer[protocol.OpenDocumentResult]) {
		d.Open(d.t.Context(), protocol.OpenDocument{Path: path}, a)
	})
}

var edits atomic.Int64

func (d *device) edit(id string, version protocol.Version, changes ...protocol.Change) protocol.EditDocumentResult {
	d.t.Helper()
	return accepted(d.t, func(a Answer[protocol.EditDocumentResult]) {
		d.Edit(protocol.EditDocument{DocumentID: id, Version: version, EditID: fmt.Sprintf("e_%d", edits.Add(1)), Changes: changes}, a)
	})
}

func (d *device) save(id string, version protocol.Version) *protocol.Error {
	d.t.Helper()
	return d.saveOne(protocol.DocumentToSave{DocumentVersion: protocol.DocumentVersion{DocumentID: id, Version: version}})
}

func (d *device) saveOne(document protocol.DocumentToSave) *protocol.Error {
	d.t.Helper()
	result := accepted(d.t, func(a Answer[protocol.SaveDocumentsResult]) {
		d.Save(d.t.Context(), protocol.SaveDocuments{Documents: []protocol.DocumentToSave{document}}, a)
	})
	return result.Documents[0].Error
}

func put(at int, text string) protocol.Change {
	return protocol.Change{Start: protocol.ByteOffset(at), End: protocol.ByteOffset(at), Text: text}
}

func TestUnsavedEditsSurviveTheRunnerBeingKilled(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	path := desk.write("notes.txt", "one\ntwo\n")
	mac := newDevice(t, desk.store, "Mac")
	opened := mac.open(path)
	edited := mac.edit(opened.DocumentID, 1, put(3, "!"))

	// Act
	store := desk.killed()
	listed := store.Unsaved(func(string) bool { return true })
	elsewhere := newDevice(t, store, "iPad").open(path)

	// Assert
	if *elsewhere.Text.Text != "one!\ntwo\n" || elsewhere.DocumentID != opened.DocumentID || elsewhere.Version != edited.Version || !elsewhere.State.Unsaved {
		t.Errorf("another device got %+v", elsewhere)
	}
	if len(listed) != 1 || listed[0].Path != path {
		t.Errorf("the files with unsaved edits are %+v", listed)
	}
	desk.expect("notes.txt", "one\ntwo\n")
}

func TestAnEditSentAgainIsMadeOnceEvenByAnotherRunner(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	path := desk.write("notes.txt", "one\n")
	mac := newDevice(t, desk.store, "Mac")
	id := mac.open(path).DocumentID
	edit := protocol.EditDocument{DocumentID: id, Version: 1, EditID: "e_once", Changes: []protocol.Change{put(3, "!")}}
	first := accepted(t, func(a Answer[protocol.EditDocumentResult]) { mac.Edit(edit, a) })

	// Act
	again := accepted(t, func(a Answer[protocol.EditDocumentResult]) { mac.Edit(edit, a) })
	store := desk.killed()
	later := accepted(t, func(a Answer[protocol.EditDocumentResult]) { newDevice(t, store, "Mac").Edit(edit, a) })

	// Assert
	if again.Version != first.Version || later.Version != first.Version || later.Merged != nil {
		t.Errorf("got the versions %d, %d, and %d", first.Version, again.Version, later.Version)
	}
	if text := *newDevice(t, store, "iPad").open(path).Text.Text; text != "one!\n" {
		t.Errorf("the text is %q", text)
	}
}

// Every image has to be the same once it's read back, whatever happened to it.
func TestTheJournalSaysWhatMemoryDoes(t *testing.T) {
	for name, small := range map[string]int64{"kept whole": 0, "kept as parts": 1} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			theJournalSaysWhatMemoryDoes(t, newDeskOf(t, small))
		})
	}
}

func theJournalSaysWhatMemoryDoes(t *testing.T, desk *desk) {
	t.Helper()
	random := rand.New(rand.NewPCG(1, 2)) //nolint:gosec // G404: only made-up edits come from it.
	path := desk.write("notes.txt", "one\ntwo\nthree\nfour\n")
	mac, ipad := newDevice(t, desk.store, "Mac"), newDevice(t, desk.store, "iPad")
	id := mac.open(path).DocumentID
	ipad.open(path)
	known := map[protocol.Version]string{1: "one\ntwo\nthree\nfour\n"}
	for i := range 250 {
		// Act
		document := desk.store.byID[id]
		document.mu.Lock()
		current := document.image.Version
		document.mu.Unlock()
		version := max(1, current-protocol.Version(random.IntN(4)))
		text, ok := known[version]
		switch action := random.IntN(12); {
		case action < 8 && ok:
			at := strings.Index(text, "\n")*random.IntN(2) + 1
			change := put(min(at, len(text)), []string{"x", "y\n", "\u00e9"}[random.IntN(3)])
			if random.IntN(3) == 0 && len(text) > 2 && text[0] < 0x80 {
				change = protocol.Change{Start: 0, End: 1, Text: "z"}
			}
			by := []*device{mac, ipad}[random.IntN(2)]
			after, err := protocol.Apply(rope.New(text), []protocol.Change{change})
			must(t, err)
			known[by.edit(id, version, change).Version] = after.String()
		case action == 8:
			_ = mac.save(id, current)
		case action == 9:
			desk.write("notes.txt", fmt.Sprintf("one\n%d\nthree\nfour\n", i))
		case action == 10:
			document.mu.Lock()
			_ = desk.store.refresh(t.Context(), document)
			document.mu.Unlock()
		case action == 11:
			_, _ = answered(t, func(a Answer[protocol.EditDocumentResult]) {
				ipad.Revert(t.Context(), protocol.DocumentVersion{DocumentID: id, Version: current}, a)
			})
		}

		// Assert
		document.mu.Lock()
		image := document.image
		kept := desk.journaled(id)
		document.mu.Unlock()
		if image.hasSomethingToLose() && !isSame(t, kept, image) {
			t.Fatalf("after %d steps, the journal has\n%+v\nand memory\n%+v", i, kept, image)
		}
		known[image.Version] = image.Text.String()
		for version, text := range known {
			if got, ok := image.at(version); ok && got.String() != text {
				t.Fatalf("version %d was %q, and is %q", version, text, got.String())
			}
		}
		for _, conflict := range image.Conflicts {
			if conflict.isFromFile() && between(image.Base, conflict.FileStart, conflict.FileEnd) != *conflict.Other {
				t.Fatalf("a conflict has %q, and the file %q", *conflict.Other, between(image.Base, conflict.FileStart, conflict.FileEnd))
			}
		}
	}
}

func isSame(t *testing.T, one, other image) bool {
	t.Helper()
	var bodies [2]string
	for i, image := range []image{one, other} {
		body, err := json.Marshal(struct {
			Details    details
			Text, Base string
			Writing    *writing
			Past       []past
			Edits      []madeEdit
		}{image.details, image.Text.String(), image.Base.String(), image.Writing, image.Past, image.Edits})
		must(t, err)
		bodies[i] = string(body)
	}
	return reflect.DeepEqual(bodies[0], bodies[1])
}

func TestASaveNeverWritesOverAnotherProgramsChange(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	path := desk.write("notes.txt", "one\ntwo\nthree\n")
	mac := newDevice(t, desk.store, "Mac")
	id := mac.open(path).DocumentID
	edited := mac.edit(id, 1, put(3, "!"))
	desk.write("notes.txt", "one\ntwo\nfour\n")

	// Act
	refusal := mac.save(id, edited.Version)

	// Assert
	if refusal == nil || refusal.Code != protocol.CodeOutOfDate {
		t.Fatalf("got %v", refusal)
	}
	desk.expect("notes.txt", "one\ntwo\nfour\n")
	changed := mac.hears(func(c protocol.DocumentChanged) bool { return c.By.Kind == "file" })
	if refusal := mac.save(id, changed.Version); refusal != nil {
		t.Fatalf("the next save got %v", refusal)
	}
	desk.expect("notes.txt", "one!\ntwo\nfour\n")
}

func TestWhatIsWrittenToAFileJustAfterItIsReplacedIsMerged(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	path := desk.write("notes.txt", "one\ntwo\nthree\n")
	mac := newDevice(t, desk.store, "Mac")
	id := mac.open(path).DocumentID
	edited := mac.edit(id, 1, put(3, "!"))
	late, err := os.OpenFile(path, os.O_WRONLY|os.O_APPEND, 0) //nolint:gosec // G304: the same.
	must(t, err)
	defer func() { _ = late.Close() }()

	// Act
	if refusal := mac.save(id, edited.Version); refusal != nil {
		t.Fatal(refusal)
	}
	_, err = late.WriteString("late\n")
	must(t, err)

	// Assert
	changed := mac.hears(func(c protocol.DocumentChanged) bool { return len(c.Changes) > 0 })
	if changed.Changes[0].Text != "late\n" || !changed.State.Unsaved {
		t.Errorf("it heard %+v", changed)
	}
	desk.expect("notes.txt", "one!\ntwo\nthree\n")
}

func TestAReplacedFileThatIsOnlyEmptiedChangesNothing(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	path := desk.write("notes.txt", "one\ntwo\n")
	mac := newDevice(t, desk.store, "Mac")
	id := mac.open(path).DocumentID
	edited := mac.edit(id, 1, put(3, "!"))
	late, err := os.OpenFile(path, os.O_WRONLY, 0) //nolint:gosec // G304: the same.
	must(t, err)
	defer func() { _ = late.Close() }()

	// Act
	if refusal := mac.save(id, edited.Version); refusal != nil {
		t.Fatal(refusal)
	}
	must(t, late.Truncate(0))
	desk.store.late.Wait()

	// Assert
	if opened := mac.open(path); *opened.Text.Text != "one!\ntwo\n" || len(opened.State.Conflicts) > 0 || opened.State.Unsaved {
		t.Errorf("it has %q, and %+v", *opened.Text.Text, opened.State)
	}
}

func TestAFileIsSavedInTheEncodingItWasReadIn(t *testing.T) {
	t.Parallel()
	texts := map[string][2]string{
		"utf-8":     {"caf\u00e9\r\n", "caf\u00e9!\r\n"},
		"utf-8-bom": {"\xEF\xBB\xBFcaf\u00e9\r\n", "\xEF\xBB\xBFcaf\u00e9!\r\n"},
		"utf-16le":  {"\xFF\xFEc\x00a\x00f\x00\xE9\x00\r\x00\n\x00", "\xFF\xFEc\x00a\x00f\x00\xE9\x00!\x00\r\x00\n\x00"},
		"utf-16be":  {"\xFE\xFF\x00c\x00a\x00f\x00\xE9\x00\r\x00\n", "\xFE\xFF\x00c\x00a\x00f\x00\xE9\x00!\x00\r\x00\n"},
		"latin-1":   {"caf\xE9\r\n", "caf\xE9!\r\n"},
	}
	for encoding, text := range texts {
		t.Run(encoding, func(t *testing.T) {
			// Arrange
			desk := newDesk(t)
			mac := newDevice(t, desk.store, "Mac")
			opened := mac.open(desk.write("notes.txt", text[0]))

			// Act
			edited := mac.edit(opened.DocumentID, 1, put(5, "!"))
			refusal := mac.save(opened.DocumentID, edited.Version)

			// Assert
			if refusal != nil || opened.State.Encoding != encoding || *opened.Text.Text != "caf\u00e9\r\n" {
				t.Errorf("got %+v, and saving %v", opened, refusal)
			}
			desk.expect("notes.txt", text[1])
		})
	}
}

func TestAFileThatWouldBeMissedIsSavedInPlace(t *testing.T) {
	t.Parallel()
	for name, arrange := range map[string]func(desk *desk, path string){
		"with two names": func(desk *desk, path string) { must(desk.t, os.Link(path, path+"-too")) },
		"by the setting": func(desk *desk, _ string) {
			body, err := json.Marshal(map[string][]string{"saveInPlace": {desk.folder}})
			must(desk.t, err)
			must(desk.t, os.WriteFile(filepath.Join(desk.data, "settings.json"), body, 0o600))
		},
	} {
		t.Run(name, func(t *testing.T) {
			// Arrange
			desk := newDesk(t)
			path := desk.write("notes.txt", "one\n")
			arrange(desk, path)
			before, err := os.Stat(path)
			must(t, err)
			mac := newDevice(t, desk.store, "Mac")
			id := mac.open(path).DocumentID

			// Act
			refusal := mac.save(id, mac.edit(id, 1, put(3, "!")).Version)

			// Assert
			after, err := os.Stat(path)
			must(t, err)
			if refusal != nil || !os.SameFile(before, after) {
				t.Errorf("saving got %v, and it's the same file: %t", refusal, os.SameFile(before, after))
			}
			desk.expect("notes.txt", "one!\n")
		})
	}
}

func TestASaveInPlaceThatWasCutOffIsFinishedByTheNextRunner(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	path := desk.write("notes.txt", "one\ntwo\n")
	mac := newDevice(t, desk.store, "Mac")
	id := mac.open(path).DocumentID
	mac.edit(id, 1, put(0, "zero\n"))
	mac.Leave()
	document := desk.store.byID[id]
	document.mu.Lock()
	next := document.image.draft()
	must(t, next.do(operation{Kind: startWriting}))
	if refusal := desk.store.keep(document, next); refusal != nil {
		t.Fatal(refusal)
	}
	document.mu.Unlock()
	store := desk.killed()
	desk.write("notes.txt", "zerotwo\n\ntwo\n") // The new end is there, and half of the new start.

	// Act
	store.Resume(t.Context())

	// Assert
	desk.expect("notes.txt", "zero\none\ntwo\n")
	if listed := store.Unsaved(func(string) bool { return true }); len(listed) > 0 {
		t.Errorf("it still has unsaved edits: %+v", listed)
	}
}

func TestWhatASaveHadStartedIsDeletedByTheNextRunner(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	path := desk.write("notes.txt", "one\n")
	mac := newDevice(t, desk.store, "Mac")
	id := mac.open(path).DocumentID
	mac.edit(id, 1, put(3, "!"))
	partial := desk.write(".transom-LEFTOVER22", "one!")
	document := desk.store.byID[id]
	document.mu.Lock()
	next := document.image.draft()
	next.Partial = partial
	if refusal := desk.store.keep(document, next); refusal != nil {
		t.Fatal(refusal)
	}
	document.mu.Unlock()

	// Act
	desk.killed().Resume(t.Context())

	// Assert
	if _, err := os.Stat(partial); !errors.Is(err, fs.ErrNotExist) {
		t.Errorf("it's still there: %v", err)
	}
	desk.expect("notes.txt", "one\n")
}

func revision(t *testing.T, path string) string {
	t.Helper()
	info, err := os.Stat(path)
	must(t, err)
	return files.RevisionOf(info)
}

func (d *device) together(id string, isSaved bool, files ...protocol.FileChanges) protocol.ChangeTogetherResult {
	d.t.Helper()
	return accepted(d.t, func(a Answer[protocol.ChangeTogetherResult]) {
		d.ChangeTogether(d.t.Context(), protocol.ChangeTogether{GroupID: id, Files: files, Save: isSaved}, a)
	})
}

func TestManyFilesChangeAndGoBackAsOneStep(t *testing.T) {
	t.Parallel()
	for _, isSaved := range []bool{true, false} {
		// Arrange
		desk := newDesk(t)
		a, b := desk.write("a.txt", "total\n"), desk.write("b.txt", "a total\n")
		mac := newDevice(t, desk.store, "Mac")
		id := mac.open(a).DocumentID
		changes := []protocol.FileChanges{
			{Path: a, DocumentID: id, Version: 1, Changes: []protocol.Change{{Start: 0, End: 5, Text: "sum"}}},
			{Path: b, Revision: revision(t, b), Changes: []protocol.Change{{Start: 2, End: 7, Text: "sum"}}},
		}

		// Act
		made := mac.together("g_1", isSaved, changes...)
		again := mac.together("g_1", isSaved, changes...)

		// Assert
		if isSaved {
			desk.expect("a.txt", "sum\n")
			desk.expect("b.txt", "a sum\n")
		} else {
			desk.expect("b.txt", "a total\n")
		}
		if !reflect.DeepEqual(made, again) || made.Files[1].State.Unsaved == isSaved {
			t.Errorf("got %+v, and then %+v", made, again)
		}

		// Act
		undo := func(a Answer[protocol.ChangeTogetherResult]) { mac.UndoTogether(t.Context(), "g_1", a) }
		undone := accepted(t, undo)
		twice := accepted(t, undo)

		// Assert
		desk.expect("a.txt", "total\n")
		desk.expect("b.txt", "a total\n")
		if !reflect.DeepEqual(undone, twice) || undone.Files[0].State.Unsaved || undone.Files[1].State.Unsaved {
			t.Errorf("undoing got %+v, and then %+v", undone, twice)
		}
	}
}

func TestNoFileChangesWhenOneIsNotAsGiven(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	a, b := desk.write("a.txt", "total\n"), desk.write("b.txt", "total\n")
	mac := newDevice(t, desk.store, "Mac")
	change := []protocol.Change{{Start: 0, End: 5, Text: "sum"}}
	group := protocol.ChangeTogether{GroupID: "g_1", Save: true, Files: []protocol.FileChanges{
		{Path: a, Revision: revision(t, a), Changes: change}, {Path: b, Revision: revision(t, b), Changes: change},
		{Path: desk.path("gone.txt"), Revision: "r_1", Changes: change},
	}}
	ask := func(a Answer[protocol.ChangeTogetherResult]) { mac.ChangeTogether(t.Context(), group, a) }

	// Act
	missing := refused(t, protocol.CodeOutOfDate, ask)
	group.Files = group.Files[:2]
	desk.write("b.txt", "total!\n")
	changed := refused(t, protocol.CodeOutOfDate, ask)

	// Assert
	if !strings.Contains(string(missing.Data), "gone.txt") || !strings.Contains(string(changed.Data), "b.txt") || strings.Contains(string(changed.Data), "a.txt") {
		t.Errorf("got %s, and then %s", missing.Data, changed.Data)
	}
	desk.expect("a.txt", "total\n")
	desk.expect("b.txt", "total!\n")
	if listed := desk.store.Unsaved(func(string) bool { return true }); len(listed) > 0 {
		t.Errorf("there are unsaved edits: %+v", listed)
	}
}

func TestManyFilesThatWereNotAllSavedAreByTheNextRunner(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	desk.write("a.txt", "total\n")
	desk.write("b.txt", "total\n")
	mac := newDevice(t, desk.store, "Mac")
	g := group{ID: "g_1", IsSaved: true, By: "Mac"}
	var steps []step
	for _, name := range []string{"a.txt", "b.txt"} {
		document := desk.store.byID[mac.open(desk.path(name)).DocumentID]
		document.mu.Lock()
		defer document.mu.Unlock()
		next := document.image.draft()
		changes := []protocol.Change{{Start: 0, End: 5, Text: "sum"}}
		must(t, next.advance(2, changes, protocol.Source{Kind: "command"}))
		g.Files = append(g.Files, groupFile{DocumentID: next.ID, Path: next.Path, Version: 2, Undo: inverse(rope.New("total\n"), changes)})
		steps = append(steps, step{document: document, draft: next})
	}
	must(t, desk.store.commit(steps, nil, g))
	store := desk.killed()
	desk.write("a.txt", "sum\n") // Only this one had been saved.

	// Act
	store.Resume(t.Context())

	// Assert
	desk.expect("a.txt", "sum\n")
	desk.expect("b.txt", "sum\n")
	accepted(t, func(a Answer[protocol.ChangeTogetherResult]) {
		newDevice(t, store, "Mac").UndoTogether(t.Context(), "g_1", a)
	})
	desk.expect("a.txt", "total\n")
	desk.expect("b.txt", "total\n")
}

func TestUnsavedEditsFollowAFileThatIsMoved(t *testing.T) {
	t.Parallel()
	for name, move := range map[string]func(desk *desk, mac *device){
		"by a client, with its folder": func(desk *desk, mac *device) {
			asked := protocol.FromTo{From: desk.path("in"), To: desk.path("out")}
			accepted(desk.t, func(a Answer[protocol.Empty]) {
				mac.Move(desk.t.Context(), asked, func() *protocol.Error { must(desk.t, os.Rename(asked.From, asked.To)); return nil }, a)
			})
		},
		"by another program": func(desk *desk, _ *device) {
			must(desk.t, os.Mkdir(desk.path("out"), 0o700))
			must(desk.t, os.Rename(desk.path("in/notes.txt"), desk.path("in/moved.txt")))
		},
	} {
		t.Run(name, func(t *testing.T) {
			// Arrange
			desk := newDesk(t)
			path := desk.write("in/notes.txt", "one\n")
			mac := newDevice(t, desk.store, "Mac")
			id := mac.open(path).DocumentID
			edited := mac.edit(id, 1, put(3, "!"))

			// Act
			move(desk, mac)

			// Assert
			changed := mac.hears(func(c protocol.DocumentChanged) bool { return c.State.Path != path })
			if changed.State.File != "present" || !changed.State.Unsaved || changed.Version != edited.Version {
				t.Errorf("it heard %+v", changed)
			}
			if refusal := mac.save(id, edited.Version); refusal != nil {
				t.Errorf("saving got %v", refusal)
			}
			name, err := filepath.Rel(desk.folder, changed.State.Path)
			must(t, err)
			desk.expect(name, "one!\n")
			if _, err := os.Stat(path); !errors.Is(err, fs.ErrNotExist) {
				t.Errorf("the old path has something: %v", err)
			}
		})
	}
}

func TestAProgramThatKeepsABackupIsNotARename(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	path := desk.write("notes.txt", "one\ntwo\n")
	mac := newDevice(t, desk.store, "Mac")
	mac.open(path)

	// Act
	must(t, os.Rename(path, path+"~"))
	desk.write("notes.txt", "one\n2\n")

	// Assert
	changed := mac.hears(func(c protocol.DocumentChanged) bool { return len(c.Changes) > 0 })
	if changed.State.Path != path || changed.Changes[0].Text != "2" {
		t.Errorf("it heard %+v", changed)
	}
}

func TestADeletedFileKeepsItsEditsAndItsPlace(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	path := desk.write("notes.txt", "one\n")
	mac := newDevice(t, desk.store, "Mac")
	id := mac.open(path).DocumentID
	edited := mac.edit(id, 1, put(3, "!"))

	// Act
	must(t, os.Remove(path))
	mac.hears(func(c protocol.DocumentChanged) bool { return c.State.File == "missing" })

	// Assert
	if !desk.store.IsTaken(t.Context(), path) || desk.store.IsTaken(t.Context(), desk.path("other.txt")) {
		t.Error("something else can take its place")
	}
	_ = refused(t, protocol.CodeAlreadyExists, func(a Answer[protocol.Empty]) {
		mac.Move(t.Context(), protocol.FromTo{From: desk.write("b.txt", ""), To: path}, func() *protocol.Error { t.Error("it was moved"); return nil }, a)
	})
	if refusal := mac.save(id, edited.Version); refusal != nil {
		t.Fatal(refusal)
	}
	desk.expect("notes.txt", "one!\n")
}

func TestASaveNobodyAskedForNeverMakesADeletedFileAgain(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	path := desk.write("notes.txt", "one\n")
	mac := newDevice(t, desk.store, "Mac")
	id := mac.open(path).DocumentID
	edited := mac.edit(id, 1, put(3, "!"))
	document := protocol.DocumentToSave{
		DocumentVersion: protocol.DocumentVersion{DocumentID: id, Version: edited.Version}, IfPresent: true,
	}
	must(t, os.Remove(path))

	// Act, before anything else can have told the runner, and again once it knows
	for range 2 {
		refusal := mac.saveOne(document)

		// Assert
		if refusal == nil || refusal.Code != protocol.CodeOutOfDate {
			t.Fatalf("got %v", refusal)
		}
		if _, err := os.Lstat(path); !errors.Is(err, fs.ErrNotExist) {
			t.Fatalf("the file is there: %v", err)
		}
	}
	mac.hears(func(c protocol.DocumentChanged) bool { return c.State.File == "missing" && c.State.Unsaved })
	if refusal := mac.save(id, edited.Version); refusal != nil {
		t.Fatal(refusal)
	}
	desk.expect("notes.txt", "one!\n")
	document.Version = mac.edit(id, edited.Version, put(0, "> ")).Version
	if refusal := mac.saveOne(document); refusal != nil {
		t.Fatal(refusal)
	}
	desk.expect("notes.txt", "> one!\n")
}

func TestADeletedFilesOldVersionNeverMeansNoText(t *testing.T) {
	t.Parallel()
	for name, isOpen := range map[string]bool{"deleted while open": true, "deleted while closed": false} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			// Arrange
			desk := newDesk(t)
			path := desk.write("notes.txt", "caf\xe9\n")
			laptop := newDevice(t, desk.store, "Laptop")
			opened := laptop.open(path)
			if !isOpen {
				laptop.Leave()
			}
			must(t, os.Remove(path))
			if isOpen {
				laptop.hears(func(c protocol.DocumentChanged) bool { return c.State.File == "missing" })
				laptop.Leave()
			}
			back := newDevice(t, desk.store, "Laptop")

			// Act
			again := accepted(t, func(a Answer[protocol.OpenDocumentResult]) {
				back.Open(t.Context(), protocol.OpenDocument{
					Path: path, Have: &protocol.Have{DocumentID: opened.DocumentID, Version: opened.Version, Hash: hashOf(rope.New(*opened.Text.Text))},
				}, a)
			})
			given := accepted(t, func(a Answer[protocol.UploadDocumentResult]) {
				back.Upload(protocol.UploadDocument{DocumentID: again.DocumentID, Text: *opened.Text.Text, Done: true, Keep: true}, a)
			})

			// Assert
			if again.DocumentID != opened.DocumentID || again.Version != opened.Version+1 || again.Text.Text != nil || again.State.File != "missing" {
				t.Errorf("got %+v", again)
			}
			if refusal := back.save(again.DocumentID, given.Version); refusal != nil {
				t.Fatal(refusal)
			}
			desk.expect("notes.txt", "caf\xe9\n")
		})
	}
}

func TestARunnerWithAnOlderCopyGivesTheDocumentANewID(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	path := desk.write("notes.txt", "one\n")
	mac := newDevice(t, desk.store, "Mac")
	id := mac.open(path).DocumentID
	mac.edit(id, 1, put(3, "!"))
	older := desk.killed()

	// Act
	ahead := protocol.OpenDocument{Path: path, Have: &protocol.Have{DocumentID: id, Version: 9, Hash: hashOf(rope.New("one!?\n"))}}
	opened := accepted(t, func(a Answer[protocol.OpenDocumentResult]) { newDevice(t, older, "Mac").Open(t.Context(), ahead, a) })

	// Assert
	if opened.DocumentID == id || opened.From != nil || *opened.Text.Text != "one!\n" {
		t.Errorf("got %+v", opened)
	}
}

func TestALargeTextArrivesInPieces(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	text := strings.Repeat("\u20ac23456789\n", 100_000)
	mac, ipad := newDevice(t, desk.store, "Mac"), newDevice(t, desk.store, "iPad")
	path := desk.write("large.txt", text)
	opened := mac.open(path)
	ipad.open(path)
	ipad.edit(opened.DocumentID, 1, put(0, "changed meanwhile\n"))
	got := *opened.Text.Text

	// Act
	for len(got) < len(text) {
		at := protocol.ByteOffset(len(got))
		piece, refusal := mac.Read(protocol.ReadDocument{
			DocumentID: opened.DocumentID, Version: opened.Version, Offset: &at, Length: 300_001,
		})
		if refusal != nil || piece.Line != int64(strings.Count(got, "\n")) {
			t.Fatalf("got the line %d, %v", piece.Line, refusal)
		}
		got += piece.Text
	}

	// Assert
	if got != text || len(*opened.Text.Text) > firstPiece || opened.Size != int64(len(text)) {
		t.Errorf("got %d of %d bytes", len(got), len(text))
	}
	inside := protocol.ByteOffset(1)
	piece, refusal := mac.Read(protocol.ReadDocument{DocumentID: opened.DocumentID, Version: 1, Offset: &inside, Length: 9})
	if refusal != nil || piece.Offset != 0 || piece.Text != "\u20ac2345678" {
		t.Errorf("from inside a character, it got %q at %d, %v", piece.Text, piece.Offset, refusal)
	}

}

func TestAnEditThatCannotBeKeptIsRefused(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	mac := newDevice(t, desk.store, "Mac")
	id := mac.open(desk.write("notes.txt", "one\n")).DocumentID
	must(t, desk.store.journal.Close())
	edit := protocol.EditDocument{DocumentID: id, Version: 1, EditID: "e_lost", Changes: []protocol.Change{put(3, "!")}}

	// Act
	must(t, os.Chmod(desk.data, 0o500)) //nolint:gosec // G302: a folder needs its search bit.
	refusal := refused(t, protocol.CodeWriteFailed, func(a Answer[protocol.EditDocumentResult]) { mac.Edit(edit, a) })
	must(t, os.Chmod(desk.data, 0o700)) //nolint:gosec // G302: the same.
	kept := accepted(t, func(a Answer[protocol.EditDocumentResult]) { mac.Edit(edit, a) })

	// Assert
	if kept.Version != 2 || strings.Contains(refusal.Message, desk.data) {
		t.Errorf("got %v, and then %+v", refusal, kept)
	}
	if text := *newDevice(t, desk.killed(), "iPad").open(desk.path("notes.txt")).Text.Text; text != "one!\n" {
		t.Errorf("the next runner has %q", text)
	}
}

func TestAFileThatCannotBeWrittenIsNotSaved(t *testing.T) {
	t.Parallel()
	if os.Getuid() == 0 {
		t.Skip("root can write to anything")
	}
	// Arrange
	desk := newDesk(t)
	path := desk.write("notes.txt", "one\n")
	must(t, os.Chmod(path, 0o400))
	mac := newDevice(t, desk.store, "Mac")
	opened := mac.open(path)

	// Act
	edited := mac.edit(opened.DocumentID, 1, put(3, "!"))
	refusal := mac.save(opened.DocumentID, edited.Version)

	// Assert
	if opened.State.Writable || refusal == nil || refusal.Code != protocol.CodeWriteFailed {
		t.Errorf("it's writable: %t, and saving got %v", opened.State.Writable, refusal)
	}
	desk.expect("notes.txt", "one\n")
	if !saving.IsWritable(desk.folder) || len(desk.store.Unsaved(func(string) bool { return true })) != 1 {
		t.Error("the edits are gone")
	}
}

func TestReadingAFileAgainInAnotherEncoding(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	mac := newDevice(t, desk.store, "Mac")
	id := mac.open(desk.write("notes.txt", "caf\u00e9\n")).DocumentID
	again := func(version protocol.Version) func(Answer[protocol.EditDocumentResult]) {
		return func(a Answer[protocol.EditDocumentResult]) {
			mac.SetEncoding(t.Context(), protocol.SetEncoding{DocumentID: id, Version: version, Encoding: "latin-1", Reread: true}, a)
		}
	}

	// Act
	result := accepted(t, again(1))
	edited := mac.edit(id, 2, put(0, "x"))
	_ = refused(t, protocol.CodeHasUnsavedEdits, again(edited.Version))
	refusal := mac.save(id, edited.Version)

	// Assert
	if result.State.Encoding != "latin-1" || result.State.Unsaved || result.Merged == nil || refusal != nil {
		t.Errorf("got %+v, and saving %v", result, refusal)
	}
	desk.expect("notes.txt", "xcaf\u00e9\n")
}

func TestOpeningAPathGivesTheFileThatIsThereNow(t *testing.T) {
	t.Parallel()
	// Arrange
	desk := newDesk(t)
	path := desk.write("notes.txt", "one\n")
	mac := newDevice(t, desk.store, "Mac")
	first := mac.open(path)
	accepted(t, func(a Answer[protocol.Empty]) { mac.Close(first.DocumentID, a) })
	must(t, os.Rename(path, desk.path("renamed.txt")))
	desk.write("notes.txt", "another\n")

	// Act
	opened := mac.open(path)
	renamed := mac.open(desk.path("renamed.txt"))

	// Assert
	if *opened.Text.Text != "another\n" || opened.State.Path != path {
		t.Errorf("the path gave %q at %s", *opened.Text.Text, opened.State.Path)
	}
	if renamed.DocumentID != first.DocumentID || *renamed.Text.Text != "one\n" {
		t.Errorf("the renamed file gave %+v, and was %s", renamed, first.DocumentID)
	}
}
