package connections

import (
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// soon is the plan's limit on how long another program's change can take to reach a client.
const soon = 200 * time.Millisecond

func must(t *testing.T, err error) {
	t.Helper()
	if err != nil {
		t.Fatal(err)
	}
}

func write(t *testing.T, path, text string) {
	t.Helper()
	must(t, os.MkdirAll(filepath.Dir(path), 0o700))
	must(t, os.WriteFile(path, []byte(text), 0o600))
}

func git(t *testing.T, folder string, arguments ...string) {
	t.Helper()
	command := exec.CommandContext(t.Context(), "git", arguments...) //nolint:gosec // G204: the test's own arguments.
	command.Dir = folder
	command.Env = []string{
		"HOME=" + folder, "PATH=" + os.Getenv("PATH"), "GIT_CONFIG_NOSYSTEM=1", "GIT_AUTHOR_NAME=Sam", "GIT_AUTHOR_EMAIL=sam@example.com",
		"GIT_COMMITTER_NAME=Sam", "GIT_COMMITTER_EMAIL=sam@example.com",
	}
	if output, err := command.CombinedOutput(); err != nil {
		t.Fatalf("git %v: %v\n%s", arguments, err, output)
	}
}

// asking sorts a client's messages, so a test can wait for an answer or a notification.
type asking struct {
	testClient

	next          int64
	notifications []protocol.Envelope
}

func (r runningServer) asking(t *testing.T) *asking {
	t.Helper()
	return &asking{testClient: r.greeted(t), next: 1}
}

func ask[Result any](a *asking, method string, params any) (Result, *protocol.Error) {
	a.t.Helper()
	encoded, err := json.Marshal(params)
	must(a.t, err)
	a.next++
	id := a.next
	message, err := json.Marshal(protocol.Envelope{JSONRPC: "2.0", ID: &id, Method: method, Params: encoded})
	must(a.t, err)
	a.send(string(message))
	var result Result
	for {
		answer := a.receive()
		if answer.ID == nil {
			a.notifications = append(a.notifications, answer)
			continue
		}
		if *answer.ID != id {
			a.t.Fatalf("got the answer to %d, want %d", *answer.ID, id)
		}
		if answer.IsRefused() {
			return result, answer.Error
		}
		must(a.t, json.Unmarshal(answer.Result, &result))
		return result, nil
	}
}

func asked[Result any](a *asking, method string, params any) Result {
	a.t.Helper()
	result, refusal := ask[Result](a, method, params)
	if refusal != nil {
		a.t.Fatalf("%s was refused: %v %s", method, refusal, refusal.Data)
	}
	return result
}

// hear waits for a notification that is as wanted.
func hear[Params any](a *asking, method string, isWanted func(Params) bool) Params {
	a.t.Helper()
	for {
		for i, notification := range a.notifications {
			if notification.Method != method {
				continue
			}
			var params Params
			must(a.t, json.Unmarshal(notification.Params, &params))
			if isWanted(params) {
				a.notifications = slices.Delete(a.notifications, i, i+1)
				return params
			}
		}
		message := a.receive()
		if message.ID != nil {
			a.t.Fatalf("got an answer nothing waits for: %+v", message)
		}
		a.notifications = append(a.notifications, message)
	}
}

func (a *asking) hearsNothing(method string) {
	a.t.Helper()
	time.Sleep(2 * soon)
	asked[protocol.Empty](a, "ping", protocol.Empty{})
	for _, notification := range a.notifications {
		if notification.Method == method {
			a.t.Errorf("heard %s %s", method, notification.Params)
		}
	}
}

func (a *asking) opened(folder string) protocol.Project {
	a.t.Helper()
	added := asked[protocol.AddProjectResult](a, "projects/add", protocol.Path{Path: folder})
	return asked[protocol.OpenProjectResult](a, "projects/open", protocol.ProjectID{ProjectID: added.Project.ProjectID}).Project
}

func (a *asking) follow(paths ...string) []protocol.Folder {
	a.t.Helper()
	list := protocol.ListFolders{Follow: true}
	for _, path := range paths {
		list.Folders = append(list.Folders, protocol.KnownFolder{Path: path})
	}
	return asked[protocol.ListFoldersResult](a, "folders/list", list).Folders
}

func folderOf(t *testing.T) string {
	t.Helper()
	folder, err := filepath.EvalSymlinks(t.TempDir())
	must(t, err)
	return folder
}

func names(folder protocol.Folder) []string {
	var found []string
	for _, entry := range folder.Entries {
		name := entry.Name
		if entry.Ignored {
			name += " (ignored)"
		}
		found = append(found, name)
	}
	return found
}

func TestProjectsAreKeptAndEveryoneHears(t *testing.T) {
	t.Parallel()
	// Arrange
	server := start(t, nil)
	one, other := server.asking(t), server.asking(t)
	folder := folderOf(t)
	must(t, os.Mkdir(filepath.Join(folder, "Shop"), 0o700))
	must(t, os.Symlink("Shop", filepath.Join(folder, "link")))

	// Act
	added := asked[protocol.AddProjectResult](one, "projects/add", protocol.Path{Path: filepath.Join(folder, "Shop")}).Project
	again := asked[protocol.AddProjectResult](one, "projects/add", protocol.Path{Path: filepath.Join(folder, "link") + "/"}).Project

	// Assert
	if added.Name != "Shop" || added.State != "ready" || added.Path != filepath.Join(folder, "Shop") || again.ProjectID != added.ProjectID {
		t.Errorf("got %+v, then %+v", added, again)
	}
	hear(other, "projects/changed", func(list protocol.ProjectList) bool { return len(list.Projects) == 1 })
	if list := asked[protocol.ProjectList](other, "projects/list", protocol.Empty{}); len(list.Projects) != 1 {
		t.Errorf("the list is %+v", list)
	}
	asked[protocol.Empty](other, "projects/remove", protocol.ProjectID{ProjectID: added.ProjectID})
	hear(one, "projects/changed", func(list protocol.ProjectList) bool { return len(list.Projects) == 0 })
	if _, refusal := ask[protocol.Empty](one, "projects/open", protocol.ProjectID{ProjectID: added.ProjectID}); refusal == nil || refusal.Code != protocol.CodeNotFound {
		t.Errorf("opening a removed project got %v", refusal)
	}
	if _, err := os.Stat(filepath.Join(folder, "Shop")); err != nil {
		t.Errorf("removing it touched its files: %v", err)
	}
}

func TestAnotherProgramsChangeReachesAClientInTime(t *testing.T) {
	// Arrange
	folder := folderOf(t)
	write(t, filepath.Join(folder, "src/a"), "")
	client := start(t, nil).asking(t)
	client.opened(folder)
	src := filepath.Join(folder, "src")
	client.follow(folder, src)

	for i := range 10 {
		// Act
		started := time.Now()
		write(t, filepath.Join(src, fmt.Sprint(i)), "")
		hear(client, "folders/changed", func(changed protocol.Paths) bool { return slices.Equal(changed.Paths, []string{src}) })

		// Assert
		if took := time.Since(started); took > soon {
			t.Errorf("it took %v", took)
		}
	}
}

func TestAClientThatComesBackLearnsWhatChanged(t *testing.T) {
	t.Parallel()
	// Arrange
	folder := folderOf(t)
	write(t, filepath.Join(folder, "same/a"), "")
	write(t, filepath.Join(folder, "different/a"), "")
	write(t, filepath.Join(folder, "deleted/a"), "")
	server := start(t, nil)
	first := server.asking(t)
	var known []protocol.KnownFolder
	for _, listed := range first.follow(filepath.Join(folder, "same"), filepath.Join(folder, "different"), filepath.Join(folder, "deleted")) {
		known = append(known, protocol.KnownFolder{Path: listed.Path, Revision: listed.Revision})
	}
	_ = first.conn.Close()

	// Act
	write(t, filepath.Join(folder, "different/b"), "")
	must(t, os.RemoveAll(filepath.Join(folder, "deleted")))
	found := asked[protocol.ListFoldersResult](server.asking(t), "folders/list", protocol.ListFolders{Folders: known, Follow: true}).Folders

	// Assert
	if !found[0].Unchanged || found[0].Entries != nil {
		t.Errorf("the same folder got %+v", found[0])
	}
	if found[1].Unchanged || !slices.Equal(names(found[1]), []string{"a", "b"}) {
		t.Errorf("the different one got %+v", found[1])
	}
	if found[2].Error == nil || found[2].Error.Code != protocol.CodeNotFound {
		t.Errorf("the deleted one got %+v", found[2])
	}
}

func TestAnIgnoredFolderIsHeardOfOnlyWhileItIsFollowed(t *testing.T) {
	t.Parallel()
	// Arrange
	folder := folderOf(t)
	git(t, folder, "init", "-q")
	write(t, filepath.Join(folder, ".gitignore"), "vendor\n")
	write(t, filepath.Join(folder, "vendor/package/a"), "")
	client := start(t, nil).asking(t)
	client.opened(folder)
	top := client.follow(folder)[0]
	if !slices.Equal(names(top), []string{".git (ignored)", ".gitignore", "vendor (ignored)"}) {
		t.Fatalf("got %v", names(top))
	}
	vendor := filepath.Join(folder, "vendor")

	// Act and assert
	write(t, filepath.Join(vendor, "one"), "")
	client.hearsNothing("folders/changed")
	client.follow(vendor)
	write(t, filepath.Join(vendor, "package/b"), "")
	client.hearsNothing("folders/changed")
	write(t, filepath.Join(vendor, "two"), "")
	hear(client, "folders/changed", func(changed protocol.Paths) bool { return slices.Equal(changed.Paths, []string{vendor}) })
	asked[protocol.Empty](client, "folders/unfollow", protocol.Paths{Paths: []string{vendor}})
	write(t, filepath.Join(vendor, "three"), "")
	client.hearsNothing("folders/changed")
}

func TestNewRulesChangeWhatIsShownAsIgnored(t *testing.T) {
	t.Parallel()
	// Arrange
	folder := folderOf(t)
	git(t, folder, "init", "-q")
	write(t, filepath.Join(folder, ".gitignore"), "vendor\n")
	write(t, filepath.Join(folder, "src/built"), "")
	client := start(t, nil).asking(t)
	client.opened(folder)
	src := filepath.Join(folder, "src")
	client.follow(src)
	time.Sleep(soon)

	// Act
	write(t, filepath.Join(folder, ".gitignore"), "built\n")

	// Assert
	hear(client, "folders/changed", func(changed protocol.Paths) bool { return slices.Contains(changed.Paths, src) })
	if found := client.follow(src)[0]; !slices.Equal(names(found), []string{"built (ignored)"}) {
		t.Errorf("got %v", names(found))
	}
}

func TestAFolderThatIsReplacedIsStillFollowed(t *testing.T) {
	t.Parallel()
	// Arrange
	folder := folderOf(t)
	src := filepath.Join(folder, "src")
	write(t, filepath.Join(src, "a"), "")
	client := start(t, nil).asking(t)
	client.follow(src)

	// Act
	must(t, os.Rename(src, filepath.Join(folder, "old")))
	write(t, filepath.Join(src, "b"), "")
	hear(client, "folders/changed", func(changed protocol.Paths) bool { return slices.Contains(changed.Paths, src) })
	client.follow(src)
	write(t, filepath.Join(src, "c"), "")

	// Assert
	hear(client, "folders/changed", func(changed protocol.Paths) bool { return slices.Contains(changed.Paths, src) })
	must(t, os.RemoveAll(src))
	hear(client, "folders/changed", func(changed protocol.Paths) bool { return slices.Contains(changed.Paths, src) })
	if found := client.follow(src)[0]; found.Error == nil {
		t.Errorf("once deleted, got %+v", found)
	}
}

func TestThousandsOfChangesAreAFewNotifications(t *testing.T) {
	t.Parallel()
	// Arrange
	folder := folderOf(t)
	git(t, folder, "init", "-q", "-b", "main")
	write(t, filepath.Join(folder, "a"), "")
	git(t, folder, "add", "a")
	git(t, folder, "commit", "-qm", "One")
	git(t, folder, "switch", "-qc", "other")
	for i := range 3000 {
		write(t, filepath.Join(folder, "src", fmt.Sprint(i%30), fmt.Sprint(i)), "")
	}
	git(t, folder, "add", "src")
	git(t, folder, "commit", "-qm", "Two")
	client := start(t, nil).asking(t)
	client.opened(folder)
	paths := []string{folder, filepath.Join(folder, "src")}
	for i := range 30 {
		paths = append(paths, filepath.Join(folder, "src", fmt.Sprint(i)))
	}
	client.follow(paths...)

	// Act
	git(t, folder, "switch", "-q", "main")
	time.Sleep(5 * soon)
	asked[protocol.Empty](client, "ping", protocol.Empty{})

	// Assert
	heard, count := map[string]bool{}, 0
	for _, notification := range client.notifications {
		if notification.Method == "folders/changed" {
			var changed protocol.Paths
			must(t, json.Unmarshal(notification.Params, &changed))
			count++
			for _, path := range changed.Paths {
				heard[path] = true
			}
		}
	}
	if len(heard) != len(paths) || count > 20 {
		t.Errorf("%d notifications named %d of %d folders", count, len(heard), len(paths))
	}
}

func TestTheClientHearsOfANewCommit(t *testing.T) {
	t.Parallel()
	// Arrange
	folder := folderOf(t)
	path := filepath.Join(folder, "a.txt")
	write(t, path, "one\n")
	client := start(t, nil).asking(t)
	project := client.opened(folder)
	isIt := func(changed protocol.ProjectID) bool {
		return changed == protocol.ProjectID{ProjectID: project.ProjectID}
	}
	expect := func(state, text string) {
		t.Helper()
		found := asked[protocol.CommittedText](client, "git/committed", protocol.Path{Path: path})
		if found.State != state || (found.Text != nil && *found.Text != text) {
			t.Errorf("got %+v, want %s %q", found, state, text)
		}
	}
	expect("noRepository", "")

	// Act and assert
	git(t, folder, "init", "-q", "-b", "main")
	hear(client, "git/changed", isIt)
	expect("new", "")
	git(t, folder, "add", ".")
	git(t, folder, "commit", "-qm", "One")
	hear(client, "git/changed", isIt)
	expect("committed", "one\n")
	client.hearsNothing("git/changed")
	write(t, path, "two\n")
	git(t, folder, "add", ".")
	client.hearsNothing("git/changed")
	git(t, folder, "commit", "-qm", "Two")
	hear(client, "git/changed", isIt)
	expect("committed", "two\n")
	git(t, folder, "switch", "-qc", "feature/one", "HEAD~1")
	hear(client, "git/changed", isIt)
	expect("committed", "one\n")
	git(t, folder, "commit", "-qm", "Three", "--allow-empty")
	hear(client, "git/changed", isIt)
	asked[protocol.Empty](client, "projects/close", protocol.ProjectID{ProjectID: project.ProjectID})
	git(t, folder, "commit", "-qm", "Four", "--allow-empty")
	client.hearsNothing("git/changed")
}

func TestTheClientHearsWhichFilesDifferFromTheLastCommit(t *testing.T) {
	t.Parallel()
	// Arrange
	folder := folderOf(t)
	src := filepath.Join(folder, "src")
	git(t, folder, "init", "-q", "-b", "main")
	write(t, filepath.Join(src, "a.txt"), "one\n")
	git(t, folder, "add", ".")
	git(t, folder, "commit", "-qm", "One")
	server := start(t, nil)
	client := server.asking(t)
	marked := func(want ...protocol.MarkedFolder) {
		t.Helper()
		got := map[string]protocol.MarkedFolder{}
		hear(client, "git/marked", func(marked protocol.MarkedFolders) bool {
			for _, folder := range marked.Folders {
				got[folder.Path] = folder
			}
			for _, folder := range want {
				if !got[folder.Path].IsSame(folder) {
					return false
				}
			}
			return true
		})
	}

	// Act and assert
	client.follow(folder)
	client.hearsNothing("git/marked")
	project := client.opened(folder)
	marked(protocol.MarkedFolder{Path: folder})
	write(t, filepath.Join(src, "a.txt"), "two\n")
	marked(protocol.MarkedFolder{Path: folder, Changed: []string{"src"}})
	client.follow(src)
	marked(protocol.MarkedFolder{Path: src, Changed: []string{"a.txt"}})
	git(t, folder, "commit", "-qam", "Two")
	marked(protocol.MarkedFolder{Path: folder}, protocol.MarkedFolder{Path: src})
	asked[protocol.Empty](client, "folders/unfollow", protocol.Paths{Paths: []string{folder, src}})
	write(t, filepath.Join(src, "a.txt"), "three\n")
	client.hearsNothing("git/marked")
	client.follow(folder)
	marked(protocol.MarkedFolder{Path: folder, Changed: []string{"src"}})
	asked[protocol.Empty](client, "projects/close", protocol.ProjectID{ProjectID: project.ProjectID})
	git(t, folder, "commit", "-qam", "Three")
	client.hearsNothing("git/marked")
}

func TestTheClientHearsOfAChangedEditorConfig(t *testing.T) {
	t.Parallel()
	// Arrange
	above := folderOf(t)
	folder := filepath.Join(above, "shop")
	nearest := filepath.Join(folder, "src/.editorconfig")
	write(t, filepath.Join(above, ".editorconfig"), "root = true\n")
	write(t, filepath.Join(folder, "src/a.txt"), "")
	client := start(t, nil).asking(t)
	project := client.opened(folder)
	isIt := func(changed protocol.ProjectID) bool {
		return changed == protocol.ProjectID{ProjectID: project.ProjectID}
	}
	expect := func(texts ...string) {
		t.Helper()
		found := asked[protocol.EditorConfigFiles](client, "editorConfig/read", protocol.Path{Path: filepath.Join(folder, "src/a.txt")})
		var got []string
		for _, file := range found.Files {
			if strings.HasPrefix(file.Path, above) {
				got = append(got, file.Text)
			}
		}
		if !slices.Equal(got, texts) {
			t.Errorf("got %q, want %q", got, texts)
		}
	}
	expect("root = true\n")

	// Act and assert
	write(t, nearest, "[*]\n")
	hear(client, "editorConfig/changed", isIt)
	expect("[*]\n", "root = true\n")
	write(t, filepath.Join(folder, "src/b.txt"), "")
	write(t, filepath.Join(above, ".editorconfig"), "root = false\n")
	client.hearsNothing("editorConfig/changed")
	write(t, nearest, "[*]\nindent_size = 2\n")
	hear(client, "editorConfig/changed", isIt)
	must(t, os.Remove(nearest))
	hear(client, "editorConfig/changed", isIt)
	expect("root = false\n")
	asked[protocol.Empty](client, "projects/close", protocol.ProjectID{ProjectID: project.ProjectID})
	write(t, nearest, "[*]\n")
	client.hearsNothing("editorConfig/changed")
}

func TestARelativePathHasNoEditorConfig(t *testing.T) {
	t.Parallel()
	// Arrange
	client := start(t, nil).asking(t)

	// Act and assert
	refusedWith(t, client, protocol.CodeInvalidParams, "editorConfig/read", protocol.Path{Path: "src/a.txt"})
}

func TestAProjectsFolderCanGoAndComeBack(t *testing.T) {
	t.Parallel()
	// Arrange
	above := folderOf(t)
	folder := filepath.Join(above, "disk/shop")
	write(t, filepath.Join(folder, "src/a"), "")
	client := start(t, nil).asking(t)
	client.opened(folder)
	time.Sleep(soon)
	hasState := func(state string) func(protocol.ProjectList) bool {
		return func(list protocol.ProjectList) bool {
			return len(list.Projects) == 1 && list.Projects[0].State == state
		}
	}

	// Act and assert
	client.notifications = nil
	must(t, os.Rename(filepath.Join(above, "disk"), filepath.Join(above, "away")))
	hear(client, "projects/changed", hasState("missing"))
	must(t, os.Rename(filepath.Join(above, "away"), filepath.Join(above, "disk")))
	hear(client, "projects/changed", hasState("ready"))
}

func TestNothingIsWatchedOnceEveryoneHasLeft(t *testing.T) {
	t.Parallel()
	// Arrange
	folder := folderOf(t)
	git(t, folder, "init", "-q")
	write(t, filepath.Join(folder, "src/a"), "")
	var inner *Server
	server := start(t, func(s *Server) { inner = s })
	clients := []*asking{server.asking(t), server.asking(t)}
	for _, client := range clients {
		client.opened(folder)
		client.follow(folder, filepath.Join(folder, "src"))
		asked[protocol.CommittedText](client, "git/committed", protocol.Path{Path: filepath.Join(folder, "src/a")})
	}
	time.Sleep(soon)
	during := inner.Watcher.IsWatching()

	// Act
	for _, client := range clients {
		_ = client.conn.Close()
	}

	// Assert
	if !during {
		t.Error("nothing was watched while they were there")
	}
	for range 100 {
		if !inner.Watcher.IsWatching() {
			return
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Error("something is still watched")
}

func TestAFileOperationIsFinishedAfterItsClientLeaves(t *testing.T) {
	t.Parallel()
	// Arrange
	folder := folderOf(t)
	for i := range 500 {
		write(t, filepath.Join(folder, "from", fmt.Sprint(i)), "text")
	}
	client := start(t, nil).asking(t)

	// Act
	params, err := json.Marshal(protocol.FromTo{From: filepath.Join(folder, "from"), To: filepath.Join(folder, "to")})
	must(t, err)
	client.send(`{"jsonrpc":"2.0","id":9,"method":"files/duplicate","params":` + string(params) + `}`)
	client.send(`{"jsonrpc":"2.0","method":"cancel","params":{"id":9}}`)
	_ = client.conn.Close()

	// Assert
	for range 100 {
		if found, err := os.ReadDir(filepath.Join(folder, "to")); err == nil && len(found) == 500 {
			return
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Error("it was left unfinished")
}
