package files

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestTheTrashRemembersWhereThingsWere(t *testing.T) {
	// Arrange
	home := t.TempDir()
	trash := desktopTrash{home: filepath.Join(home, "Trash"), user: os.Getuid()}
	path := filepath.Join(home, "caf\u00e9 100%.tar.gz")

	// Act
	var trashed string
	for _, text := range []string{"one", "two"} {
		write(t, path, text)
		var err error
		trashed, err = trash.take(path)
		must(t, err)
	}

	// Assert
	expectOnly(t, filepath.Join(home, "Trash/files"), "caf\u00e9 100%.tar.2.gz", "caf\u00e9 100%.tar.gz")
	expectText(t, filepath.Join(home, "Trash/files/caf\u00e9 100%.tar.gz"), "one")
	expectText(t, filepath.Join(home, "Trash/files/caf\u00e9 100%.tar.2.gz"), "two")
	info, err := os.ReadFile(filepath.Join(home, "Trash/info/caf\u00e9 100%.tar.gz.trashinfo")) //nolint:gosec // G304: the test's own.
	must(t, err)
	if !strings.HasPrefix(string(info), "[Trash Info]\nPath="+home+"/caf%C3%A9%20100%25.tar.gz\nDeletionDate=2") {
		t.Errorf("got %s", info)
	}

	// Act
	must(t, trash.putBack(trashed, path))

	// Assert
	expectText(t, path, "two")
	expectOnly(t, filepath.Join(home, "Trash/files"), "caf\u00e9 100%.tar.gz")
	expectOnly(t, filepath.Join(home, "Trash/info"), "caf\u00e9 100%.tar.gz.trashinfo")
}
