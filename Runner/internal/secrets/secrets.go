// Package secrets keeps private keys: in the login Keychain on a Mac, and on Linux in files only
// their user can read, since a server has no unlocked keyring.
package secrets

import (
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"

	"github.com/tjdraper/transom/Runner/internal/privatefiles"
)

// Store keeps secrets by name. A name is made by Transom, and is safe as a file's.
type Store interface {
	// Load returns ErrNone when there's no secret by that name.
	Load(name string) ([]byte, error)
	// Save replaces one that's there.
	Save(name string, secret []byte) error
	Delete(name string) error
}

var (
	// ErrNone is returned for a name with no secret.
	ErrNone = errors.New("there's no such key")

	errReadable = errors.New("other users can read the key's file, so it can't be trusted. Make it readable only by you")
)

// Files keeps each secret in a file of its own.
type Files struct {
	Folder string
}

func (f Files) path(name string) string {
	return filepath.Join(f.Folder, name+".key")
}

// Load refuses a file that other users can read.
func (f Files) Load(name string) ([]byte, error) {
	file, err := os.Open(f.path(name))
	if errors.Is(err, fs.ErrNotExist) {
		return nil, ErrNone
	}
	if err != nil {
		return nil, errors.New("the key's file can't be opened")
	}
	defer func() { _ = file.Close() }()
	info, err := file.Stat()
	if err != nil {
		return nil, errors.New("the key's file can't be read")
	}
	if info.Mode().Perm()&0o077 != 0 {
		return nil, errReadable
	}
	secret := make([]byte, info.Size())
	if _, err := file.ReadAt(secret, 0); err != nil {
		return nil, errors.New("the key's file can't be read")
	}
	return secret, nil
}

// Save makes the folder too.
func (f Files) Save(name string, secret []byte) error {
	if err := os.MkdirAll(f.Folder, 0o700); err != nil {
		return errors.New("the folder for keys can't be made")
	}
	if err := privatefiles.Write(f.path(name), secret); err != nil {
		return fmt.Errorf("writing a key: %w", err)
	}
	return nil
}

// Delete does nothing when there's no such secret.
func (f Files) Delete(name string) error {
	if err := os.Remove(f.path(name)); err != nil && !errors.Is(err, fs.ErrNotExist) {
		return errors.New("the key's file can't be deleted")
	}
	return nil
}
