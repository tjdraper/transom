package connections

import (
	"encoding/json"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/rope"
	"github.com/tjdraper/transom/Runner/internal/textencoding"
)

// searched gives what a text search found, by the files' names.
func (a *asking) searched(search protocol.SearchText) map[string]protocol.FoundText {
	a.t.Helper()
	result := asked[protocol.SearchTextResult](a, "search/text", search)
	found := map[string]protocol.FoundText{}
	matches := 0
	a.notifications = slices.DeleteFunc(a.notifications, func(notification protocol.Envelope) bool {
		if notification.Method != "search/found" {
			return false
		}
		var told protocol.SearchFound
		must(a.t, json.Unmarshal(notification.Params, &told))
		if told.ID != a.next {
			a.t.Errorf("results came for request %d, not %d", told.ID, a.next)
		}
		for _, file := range told.Files {
			found[filepath.Base(file.Path)] = file
			matches += len(file.Matches)
		}
		return true
	})
	if result.Files != len(found) || result.Matches != matches {
		a.t.Errorf("the answer was %+v for %d matches in %d files", result, matches, len(found))
	}
	return found
}

// replacing is what the app sends for the matches someone chose.
func replacing(group string, found map[string]protocol.FoundText) protocol.ChangeTogether {
	together := protocol.ChangeTogether{GroupID: group, Save: true}
	for _, file := range found {
		changes := protocol.FileChanges{Path: file.Path, DocumentID: file.DocumentID, Version: file.Version, Revision: file.Revision}
		for _, match := range file.Matches {
			changes.Changes = append(changes.Changes, protocol.Change{Start: match.Start, End: match.End, Text: *match.Replacement})
		}
		together.Files = append(together.Files, changes)
	}
	return together
}

func (a *asking) edits(path, text string) protocol.OpenDocumentResult {
	a.t.Helper()
	opened := asked[protocol.OpenDocumentResult](a, "document/open", protocol.OpenDocument{Path: path})
	asked[protocol.EditDocumentResult](a, "document/edit", protocol.EditDocument{
		DocumentID: opened.DocumentID, EditID: "e_" + path, Version: opened.Version,
		Changes: []protocol.Change{{Start: 0, End: 0, Text: text}},
	})
	return opened
}

func bytesOf(t *testing.T, path string) string {
	t.Helper()
	data, err := os.ReadFile(path) //nolint:gosec // G304: the test's own file.
	must(t, err)
	return string(data)
}

func TestReplacingAcrossFilesKeepsEverythingElse(t *testing.T) {
	// Arrange
	folder := folderOf(t)
	latin, _, _ := textencoding.Encode(rope.New("caf\u00e9 total\n"), textencoding.Latin1)
	wide, _, _ := textencoding.Encode(rope.New("caf\u00e9 total\r\n"), textencoding.UTF16LE)
	before := map[string]string{
		"plain.txt": "one\ntotal, Total\n", "windows.txt": "\r\ntotal\r\n\r\n", "latin.txt": latin.String(), "wide.txt": wide.String(),
		"mixed.txt": "a\ntotal\r\nb", "other.txt": "subtotal\n", "edited.txt": "total\n",
	}
	for name, text := range before {
		write(t, filepath.Join(folder, name), text)
	}
	mac := start(t, nil).asking(t)
	project := mac.opened(folder)
	mac.edits(filepath.Join(folder, "edited.txt"), "unsaved total\n")
	replacement := `<$0>\n`

	// Act
	found := mac.searched(protocol.SearchText{
		ProjectID: project.ProjectID, Query: `total`, Regex: true, WholeWords: true, Limit: 1000, Replacement: &replacement,
	})
	changed := asked[protocol.ChangeTogetherResult](mac, "documents/changeTogether", replacing("g1", found))

	// Assert
	for _, file := range changed.Files {
		if file.Error != nil {
			t.Errorf("%s: %v", filepath.Base(file.Path), file.Error)
		}
	}
	latinAfter, _, _ := textencoding.Encode(rope.New("caf\u00e9 <total>\n\n"), textencoding.Latin1)
	wideAfter, _, _ := textencoding.Encode(rope.New("caf\u00e9 <total>\r\n\r\n"), textencoding.UTF16LE)
	after := map[string]string{
		"plain.txt": "one\n<total>\n, <Total>\n\n", "windows.txt": "\r\n<total>\r\n\r\n\r\n", "latin.txt": latinAfter.String(),
		"wide.txt": wideAfter.String(), "mixed.txt": "a\n<total>\n\r\nb", "other.txt": "subtotal\n",
		"edited.txt": "unsaved <total>\n\n<total>\n\n",
	}
	for name, want := range after {
		if got := bytesOf(t, filepath.Join(folder, name)); got != want {
			t.Errorf("%s is %q, want %q", name, got, want)
		}
	}

	// Act
	asked[protocol.ChangeTogetherResult](mac, "documents/undoTogether", protocol.GroupID{GroupID: "g1"})

	// Assert
	before["edited.txt"] = "unsaved total\ntotal\n"
	for name, want := range before {
		if got := bytesOf(t, filepath.Join(folder, name)); got != want {
			t.Errorf("undone, %s is %q, want %q", name, got, want)
		}
	}
}

func TestReplacingNeverOverwritesWhatChangedAfterTheSearch(t *testing.T) {
	replacement := "sum"
	tests := map[string]struct {
		text    string
		meddle  func(t *testing.T, mac *asking, path string)
		isSaved bool
	}{
		"another program wrote to it": {text: "total\n", meddle: func(t *testing.T, _ *asking, path string) {
			write(t, path, "a total\n")
		}},
		"someone typed in it": {text: "total\n", meddle: func(_ *testing.T, mac *asking, path string) {
			mac.edits(path, "a ")
		}},
		"its bytes are read another way": {text: "caf\u00e9 total\n", meddle: func(_ *testing.T, mac *asking, path string) {
			opened := asked[protocol.OpenDocumentResult](mac, "document/open", protocol.OpenDocument{Path: path})
			asked[protocol.EditDocumentResult](mac, "document/setEncoding", protocol.SetEncoding{
				DocumentID: opened.DocumentID, Version: opened.Version, Encoding: textencoding.Latin1, Reread: true,
			})
		}},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			// Arrange
			folder := folderOf(t)
			path, other := filepath.Join(folder, "a.txt"), filepath.Join(folder, "b.txt")
			write(t, path, test.text)
			write(t, other, "total\n")
			mac := start(t, nil).asking(t)
			project := mac.opened(folder)
			search := protocol.SearchText{ProjectID: project.ProjectID, Query: "total", Limit: 10, Replacement: &replacement}
			found := mac.searched(search)
			test.meddle(t, mac, path)
			want := bytesOf(t, path)

			// Act
			_, refusal := ask[protocol.ChangeTogetherResult](mac, "documents/changeTogether", replacing("g1", found))

			// Assert
			if refusal == nil || refusal.Code != protocol.CodeOutOfDate {
				t.Errorf("got %v", refusal)
			}
			if got := bytesOf(t, path) + bytesOf(t, other); got != want+"total\n" {
				t.Errorf("the files are %q", got)
			}

			// Act
			changed := asked[protocol.ChangeTogetherResult](mac, "documents/changeTogether", replacing("g2", mac.searched(search)))

			// Assert
			if len(changed.Files) != 2 || !strings.Contains(bytesOf(t, path), "sum") || strings.Contains(bytesOf(t, path), "total") {
				t.Errorf("searched again, it's %q", bytesOf(t, path))
			}
		})
	}
}

func TestUnsavedEditsAreSearchedInPlaceOfTheFile(t *testing.T) {
	// Arrange
	folder := folderOf(t)
	write(t, filepath.Join(folder, ".gitignore"), "ignored.txt\n")
	for _, name := range []string{"a.txt", "ignored.txt", "gone.txt"} {
		write(t, filepath.Join(folder, name), "saved\n")
	}
	server := start(t, nil)
	mac, phone := server.asking(t), server.asking(t)
	project := mac.opened(folder)
	edited := mac.edits(filepath.Join(folder, "a.txt"), "typed ")
	mac.edits(filepath.Join(folder, "ignored.txt"), "typed ")
	mac.edits(filepath.Join(folder, "gone.txt"), "typed ")
	must(t, os.Remove(filepath.Join(folder, "gone.txt")))

	// Act
	found := phone.searched(protocol.SearchText{ProjectID: project.ProjectID, Query: "typed saved", Limit: 10})
	withIgnored := phone.searched(protocol.SearchText{ProjectID: project.ProjectID, Query: "typed", Limit: 10, IncludeIgnored: true})
	excluded := phone.searched(protocol.SearchText{ProjectID: project.ProjectID, Query: "typed", Limit: 10, Exclude: []string{"*.txt"}})

	// Assert
	if one := found["a.txt"]; one.DocumentID != edited.DocumentID || one.Version <= edited.Version || one.Revision != "" {
		t.Errorf("got %+v", one)
	}
	if _, isFound := found["gone.txt"]; !isFound || len(found) != 2 {
		t.Errorf("found %d files, and the deleted one: %v", len(found), isFound)
	}
	if len(withIgnored) != 3 || len(excluded) != 0 {
		t.Errorf("found %d with the ignored one, and %d of those left out", len(withIgnored), len(excluded))
	}
}

func TestFilesOpenedOnAnyDeviceAreRecent(t *testing.T) {
	// Arrange
	folder := folderOf(t)
	for _, name := range []string{"a/index.php", "b/index.php", "c/index.php"} {
		write(t, filepath.Join(folder, name), "x")
	}
	server := start(t, nil)
	mac, phone := server.asking(t), server.asking(t)
	project := mac.opened(folder)
	open := func(device *asking, name string) {
		asked[protocol.OpenDocumentResult](device, "document/open", protocol.OpenDocument{Path: filepath.Join(folder, name)})
	}
	open(mac, "b/index.php")
	open(phone, "c/index.php")
	asked[protocol.Empty](mac, "files/move", protocol.FromTo{From: filepath.Join(folder, "b"), To: filepath.Join(folder, "moved")})
	find := func(query string) string {
		found := asked[protocol.SearchFilesResult](mac, "search/files", protocol.SearchFiles{ProjectID: project.ProjectID, Query: query, Limit: 10})
		var names []string
		for _, file := range found.Files {
			names = append(names, strings.TrimPrefix(file.Path, folder+"/"))
		}
		return strings.Join(names, " ")
	}

	// Act
	recent, named := find(""), find("index")

	// Assert
	if recent != "c/index.php moved/index.php" {
		t.Errorf("recent are %s", recent)
	}
	if named != "c/index.php moved/index.php a/index.php" && named != "c/index.php b/index.php a/index.php" {
		t.Errorf("by name, they are %s", named)
	}
}

func TestANewFileIsFoundOnceTheProjectHearsOfIt(t *testing.T) {
	// Arrange
	folder := folderOf(t)
	write(t, filepath.Join(folder, "a.php"), "x")
	mac := start(t, nil).asking(t)
	project := mac.opened(folder)
	mac.follow(folder)
	find := func() int {
		return len(asked[protocol.SearchFilesResult](mac, "search/files", protocol.SearchFiles{ProjectID: project.ProjectID, Query: "new", Limit: 10}).Files)
	}
	before := find()

	// Act
	write(t, filepath.Join(folder, "new.php"), "x")
	hear(mac, "folders/changed", func(changed protocol.Paths) bool { return slices.Contains(changed.Paths, folder) })

	// Assert
	if before != 0 {
		t.Errorf("found %d before it was made", before)
	}
	// The two hear of it apart.
	for giveUp := time.Now().Add(soon); find() == 0; time.Sleep(5 * time.Millisecond) {
		if time.Now().After(giveUp) {
			t.Fatal("the new file isn't found")
		}
	}
}

func TestSearchingAProjectNobodyKnowsIsRefused(t *testing.T) {
	// Arrange
	mac := start(t, nil).asking(t)

	// Act
	_, names := ask[protocol.SearchFilesResult](mac, "search/files", protocol.SearchFiles{ProjectID: "p_none", Query: "a", Limit: 1})
	_, texts := ask[protocol.SearchTextResult](mac, "search/text", protocol.SearchText{ProjectID: "p_none", Query: "a", Limit: 1})

	// Assert
	for _, refusal := range []*protocol.Error{names, texts} {
		if refusal == nil || refusal.Code != protocol.CodeNotFound {
			t.Errorf("got %v", refusal)
		}
	}
}
