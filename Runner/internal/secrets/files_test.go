package secrets

import (
	"errors"
	"os"
	"path/filepath"
	"testing"
)

func TestFilesKeepASecretUntilItIsDeleted(t *testing.T) {
	// Arrange
	files := Files{Folder: filepath.Join(t.TempDir(), "keys")}

	// Act
	_, before := files.Load("runner")
	saved := errors.Join(files.Save("runner", []byte("one")), files.Save("runner", []byte("two")))
	secret, err := files.Load("runner")
	deleted := errors.Join(files.Delete("runner"), files.Delete("runner"))
	_, after := files.Load("runner")

	// Assert
	if !errors.Is(before, ErrNone) || !errors.Is(after, ErrNone) {
		t.Errorf("with none kept, got %v and %v", before, after)
	}
	if saved != nil || err != nil || string(secret) != "two" || deleted != nil {
		t.Errorf("got %q, %v, %v, %v", secret, saved, err, deleted)
	}
}

func TestAFileOtherUsersCanReadIsRefused(t *testing.T) {
	// Arrange
	files := Files{Folder: t.TempDir()}
	if err := files.Save("runner", []byte("one")); err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(files.Folder, "runner.key")
	info, err := os.Stat(path)
	if err != nil || info.Mode().Perm() != 0o600 {
		t.Fatalf("it was written with mode %v, %v", info.Mode().Perm(), err)
	}
	if err := os.Chmod(path, 0o640); err != nil { //nolint:gosec // G302: what has to be refused.
		t.Fatal(err)
	}

	// Act
	_, err = files.Load("runner")

	// Assert
	if !errors.Is(err, errReadable) {
		t.Errorf("got %v", err)
	}
}
