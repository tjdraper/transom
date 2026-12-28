package folders

import (
	"context"
	"encoding/json"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"reflect"
	"runtime"
	"sync/atomic"
	"syscall"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

func TestListSaysWhatIsInAFolder(t *testing.T) {
	// Arrange
	folder := t.TempDir()
	must(t, os.Mkdir(filepath.Join(folder, "src"), 0o700))
	must(t, os.WriteFile(filepath.Join(folder, "Cart.php"), nil, 0o600))
	must(t, os.Symlink("Cart.php", filepath.Join(folder, "to-file")))
	must(t, os.Symlink("src", filepath.Join(folder, "to-folder")))
	must(t, os.Symlink("gone", filepath.Join(folder, "to-nothing")))
	must(t, os.Symlink(".", filepath.Join(folder, "to-itself")))
	must(t, os.Symlink("..", filepath.Join(folder, "to-above")))
	must(t, syscall.Mkfifo(filepath.Join(folder, "pipe"), 0o600))

	// Act
	entries, refusal := NewLister("/home/sam").List(t.Context(), folder)

	// Assert
	if refusal != nil {
		t.Fatal(refusal)
	}
	want := []protocol.Entry{
		{Name: "Cart.php", Kind: "file"},
		{Name: "pipe", Kind: "other"},
		{Name: "src", Kind: "folder"},
		{Name: "to-above", Kind: "other", Link: true},
		{Name: "to-file", Kind: "file", Link: true},
		{Name: "to-folder", Kind: "folder", Link: true},
		{Name: "to-itself", Kind: "other", Link: true},
		{Name: "to-nothing", Kind: "other", Link: true},
	}
	if !reflect.DeepEqual(entries, want) {
		t.Errorf("got %+v", entries)
	}
}

func TestListMarksANameItCannotSend(t *testing.T) {
	if runtime.GOOS == "darwin" {
		t.Skip("a Mac's file system refuses such a name")
	}
	// Arrange
	folder := t.TempDir()
	must(t, os.WriteFile(filepath.Join(folder, "caf\xe9"), nil, 0o600))

	// Act
	entries, refusal := NewLister("/home/sam").List(t.Context(), folder)

	// Assert
	want := []protocol.Entry{{Name: "caf\uFFFD", Kind: "file", Unusable: true}}
	if refusal != nil || !reflect.DeepEqual(entries, want) {
		t.Errorf("got %+v, %v", entries, refusal)
	}
}

func TestListRefusesWhatItCannotRead(t *testing.T) {
	folder := t.TempDir()
	file := filepath.Join(folder, "Cart.php")
	must(t, os.WriteFile(file, nil, 0o600))
	private := filepath.Join(folder, "private")
	must(t, os.Mkdir(private, 0o000))
	tests := map[string]struct {
		path string
		code protocol.Code
		data string
	}{
		"nothing there":     {filepath.Join(folder, "gone"), protocol.CodeNotFound, `{"kind":"path"}`},
		"a file":            {file, protocol.CodeUnreadable, `{"reason":"wrongKind"}`},
		"a folder it can't": {private, protocol.CodeUnreadable, `{"reason":"denied"}`},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			// Act
			_, refusal := NewLister("/home/sam").List(t.Context(), test.path)

			// Assert
			if refusal == nil || refusal.Code != test.code || string(refusal.Data) != test.data {
				t.Errorf("got %+v", refusal)
			}
		})
	}
}

func macLister(read func(string) ([]fs.DirEntry, error)) *Lister {
	lister := NewLister("/Users/sam")
	lister.isMac = true
	lister.patience = 20 * time.Millisecond
	lister.read = read
	return lister
}

func TestListSaysWhereToAllowAFolderMacOSRefuses(t *testing.T) {
	tests := map[string]struct{ path, folder, setting string }{
		"in Documents":        {"/Users/sam/Documents/shop/src", "/Users/sam/Documents", filesAndFolders},
		"the Desktop itself":  {"/Users/sam/Desktop", "/Users/sam/Desktop", filesAndFolders},
		"in another case":     {"/users/sam/downloads/shop", "/Users/sam/Downloads", filesAndFolders},
		"on another disk":     {"/Volumes/Work/shop", "/Volumes/Work", filesAndFolders},
		"in iCloud Drive":     {"/Users/sam/Library/Mobile Documents/shop", "/Users/sam/Library/Mobile Documents", filesAndFolders},
		"in the system's own": {"/Users/sam/Library/Mail", "/Users/sam/Library/Mail", fullDiskAccess},
		"only a like name":    {"/Users/sam/Documents2", "/Users/sam/Documents2", fullDiskAccess},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			// Arrange
			lister := macLister(func(path string) ([]fs.DirEntry, error) {
				return nil, &fs.PathError{Op: "open", Path: path, Err: syscall.EPERM}
			})

			// Act
			_, refusal := lister.List(t.Context(), test.path)

			// Assert
			expectNeedsAccess(t, refusal, test.folder, test.setting)
		})
	}
}

func TestListFindsAGuardedFolderThroughALink(t *testing.T) {
	// Arrange
	home, err := filepath.EvalSymlinks(t.TempDir())
	must(t, err)
	must(t, os.Mkdir(filepath.Join(home, "Documents"), 0o700))
	must(t, os.Symlink("Documents", filepath.Join(home, "work")))
	lister := macLister(func(string) ([]fs.DirEntry, error) { return nil, syscall.EPERM })
	lister.home = home

	// Act
	_, refusal := lister.List(t.Context(), filepath.Join(home, "work"))

	// Assert
	expectNeedsAccess(t, refusal, filepath.Join(home, "Documents"), filesAndFolders)
}

func TestListAsksMacOSOnlyOnceWhileItWaitsForAnAnswer(t *testing.T) {
	// Arrange
	var attempts atomic.Int32
	answered := make(chan struct{})
	lister := macLister(func(string) ([]fs.DirEntry, error) {
		attempts.Add(1)
		<-answered
		return nil, nil
	})

	// Act
	_, first := lister.List(t.Context(), "/Users/sam/Documents/shop")
	_, second := lister.List(t.Context(), "/Users/sam/Documents")
	during := attempts.Load()
	close(answered)
	lister.patience = 10 * time.Second
	entries, after := lister.List(t.Context(), "/Users/sam/Documents")

	// Assert
	expectNeedsAccess(t, first, "/Users/sam/Documents", filesAndFolders)
	expectNeedsAccess(t, second, "/Users/sam/Documents", filesAndFolders)
	if during != 1 {
		t.Errorf("opened the folder %d times while macOS was asking", during)
	}
	if after != nil || entries == nil {
		t.Errorf("once allowed, got %v, %v", entries, after)
	}
}

func TestListStopsWhenCancelled(t *testing.T) {
	// Arrange
	answered := make(chan struct{})
	defer close(answered)
	lister := NewLister("/home/sam")
	lister.read = func(string) ([]fs.DirEntry, error) { <-answered; return nil, nil }
	ctx, cancel := context.WithCancel(t.Context())
	cancel()

	// Act
	_, refusal := lister.List(ctx, "/mnt/gone")

	// Assert
	if refusal == nil || refusal.Code != protocol.CodeCancelled {
		t.Errorf("got %v", refusal)
	}
}

type longName struct{ fs.DirEntry }

var aLongName = string(make([]byte, 1<<20))

func (longName) Name() string      { return aLongName }
func (longName) Type() fs.FileMode { return 0 }

func TestListAllRefusesOnlyTheFolderTooLargeToSend(t *testing.T) {
	// Arrange
	lister := NewLister("/home/sam")
	lister.read = func(path string) ([]fs.DirEntry, error) {
		switch path {
		case "/large":
			return []fs.DirEntry{longName{}, longName{}, longName{}}, nil
		case "/gone":
			return nil, fs.ErrNotExist
		default:
			return nil, nil
		}
	}

	// Act
	result, refusal := lister.ListAll(t.Context(), protocol.ListFolders{
		Folders: []protocol.KnownFolder{{Path: "/large"}, {Path: "/gone"}, {Path: "/empty"}},
	})

	// Assert
	if refusal != nil {
		t.Fatal(refusal)
	}
	if got := result.Folders[0].Error; got == nil || string(got.Data) != `{"reason":"tooLarge"}` {
		t.Errorf("the large folder got %+v", got)
	}
	if got := result.Folders[1].Error; got == nil || got.Code != protocol.CodeNotFound {
		t.Errorf("the missing folder got %+v", got)
	}
	if body, err := json.Marshal(result.Folders[2]); err != nil || string(body) != `{"path":"/empty","entries":[]}` {
		t.Errorf("the empty folder got %s, %v", body, err)
	}
}

func expectNeedsAccess(t *testing.T, refusal *protocol.Error, folder, setting string) {
	t.Helper()
	if refusal == nil || refusal.Code != protocol.CodeUnreadable {
		t.Fatalf("got %v", refusal)
	}
	var data struct{ Reason, Folder, Setting string }
	if err := json.Unmarshal(refusal.Data, &data); err != nil {
		t.Fatal(err)
	}
	if data.Reason != "needsAccess" || data.Folder != folder || data.Setting != setting {
		t.Errorf("got %+v", data)
	}
}

func must(t *testing.T, err error) {
	t.Helper()
	if err != nil && !errors.Is(err, fs.ErrExist) {
		t.Fatal(err)
	}
}
