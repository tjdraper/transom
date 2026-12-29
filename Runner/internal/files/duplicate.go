package files

import (
	"crypto/rand"
	"os"
	"path/filepath"
)

// duplicate copies beside to first, so half a copy never has its name.
func duplicate(from, to string) error {
	if _, err := os.Lstat(to); err == nil {
		return os.ErrExist
	}
	partial := filepath.Join(filepath.Dir(to), ".transom-"+rand.Text()[:10])
	err := copyTo(from, partial)
	if err == nil {
		err = Rename(partial, to)
	}
	if err != nil {
		_ = os.RemoveAll(partial)
	}
	return err
}
