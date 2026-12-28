package folders

import (
	"context"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"reflect"
	"runtime"
	"syscall"
	"testing"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/ignoring"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/repositories"
)

func newLister() *Lister {
	reached := access.New("/home/sam")
	return NewLister(reached, &ignoring.Finder{User: repositories.NewUser(reached), Projects: func() []string { return nil }})
}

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
	entries, refusal := newLister().List(t.Context(), folder)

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
	entries, refusal := newLister().List(t.Context(), folder)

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
			_, refusal := newLister().List(t.Context(), test.path)

			// Assert
			if refusal == nil || refusal.Code != test.code || string(refusal.Data) != test.data {
				t.Errorf("got %+v", refusal)
			}
		})
	}
}

func TestListStopsWhenCancelled(t *testing.T) {
	// Arrange
	answered := make(chan struct{})
	defer close(answered)
	lister := newLister()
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

func must(t *testing.T, err error) {
	t.Helper()
	if err != nil && !errors.Is(err, fs.ErrExist) {
		t.Fatal(err)
	}
}
