package documents

import (
	"os"
	"path/filepath"

	"github.com/tjdraper/transom/Runner/internal/files"
	"github.com/tjdraper/transom/Runner/internal/saving"
)

// movedTo looks for a renamed file in the folder it was in. Linux has no way to ask where a file is by
// its number.
func movedTo(path string, identity saving.Identity) (string, bool) {
	entries, err := os.ReadDir(filepath.Dir(path))
	if err != nil {
		return "", false
	}
	for _, entry := range entries {
		if !entry.Type().IsRegular() || files.IsPartial(entry.Name()) {
			continue
		}
		moved := filepath.Join(filepath.Dir(path), entry.Name())
		if info, err := entry.Info(); err == nil && moved != path && saving.IdentityOf(info) == identity {
			return moved, true
		}
	}
	return "", false
}
