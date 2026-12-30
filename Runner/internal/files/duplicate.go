package files

import (
	"context"
	"os"
	"path/filepath"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// Duplicate copies what's on disk.
func (f *Files) Duplicate(ctx context.Context, asked protocol.DuplicateFile) *protocol.Error {
	from, to, refusal := f.reachBoth(ctx, asked.FromTo)
	if refusal != nil {
		return refusal
	}
	if asked.Replace != "" && holds(to, from) {
		// Replacing it would put what's being copied in the trash.
		return protocol.InvalidParams()
	}
	return f.refusal(to, f.make(to, asked.Placing, func(partial string) error { return copyTo(from, partial) }))
}

// duplicate copies beside to first, so half a copy never has its name.
func duplicate(from, to string) error {
	if _, err := os.Lstat(to); err == nil {
		return os.ErrExist
	}
	partial := PartialIn(filepath.Dir(to))
	err := copyTo(from, partial)
	if err == nil {
		err = Rename(partial, to)
	}
	if err != nil {
		_ = os.RemoveAll(partial)
	}
	return err
}
