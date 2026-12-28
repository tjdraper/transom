package files

import (
	"context"
	"encoding/base64"
	"encoding/binary"
	"errors"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"syscall"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/protocol"
)

const (
	readAtMost = 1 << 20

	// readTries is for a file that keeps being written while it's read.
	readTries = 3
)

// Read reads part of a file's bytes, all from one revision of it.
func (f *Files) Read(ctx context.Context, asked protocol.ReadFile) (protocol.ReadFileResult, *protocol.Error) {
	if !isUsable(asked.Path) || asked.Offset < 0 || asked.Length < 0 || asked.Length > readAtMost {
		return protocol.ReadFileResult{}, protocol.InvalidParams()
	}
	path := filepath.Clean(asked.Path)
	return access.Read(ctx, f.access, path, func() (protocol.ReadFileResult, error) {
		for range readTries {
			result, err := readOnce(path, asked)
			if !errors.Is(err, errChanging) {
				return result, err
			}
		}
		return protocol.ReadFileResult{}, protocol.OutOfDate()
	})
}

var errChanging = errors.New("the file changed while it was being read")

func readOnce(path string, asked protocol.ReadFile) (protocol.ReadFileResult, error) {
	var none protocol.ReadFileResult
	// Opening some devices does something, so it's looked at first.
	if info, err := os.Stat(path); err != nil {
		return none, err //nolint:wrapcheck // Refusal reads it.
	} else if !info.Mode().IsRegular() {
		return none, protocol.Unreadable("wrongKind", "That isn't a file.")
	}
	file, err := os.OpenFile(path, os.O_RDONLY|syscall.O_NONBLOCK, 0) //nolint:gosec // G304: a client can read any file its user can.
	if err != nil {
		return none, err //nolint:wrapcheck // The same.
	}
	defer func() { _ = file.Close() }()
	before, err := file.Stat()
	if err != nil {
		return none, err //nolint:wrapcheck // The same.
	}
	revision := revisionOf(before)
	if asked.Revision != "" && asked.Revision != revision {
		return none, protocol.OutOfDate()
	}
	data := make([]byte, min(asked.Length, max(0, before.Size()-asked.Offset)))
	count, err := file.ReadAt(data, asked.Offset)
	if err != nil && !errors.Is(err, io.EOF) {
		return none, err //nolint:wrapcheck // The same.
	}
	after, err := file.Stat()
	if err != nil {
		return none, err //nolint:wrapcheck // The same.
	}
	if revisionOf(after) != revision {
		return none, errChanging
	}
	return protocol.ReadFileResult{Data: data[:count], Size: before.Size(), Revision: revision}, nil
}

// revisionOf changes whenever a file does, and when another takes its place. It includes the time
// the system itself records, since a program can put back the time a file was modified.
func revisionOf(info fs.FileInfo) string {
	device, file, changed := identity(info)
	var bytes []byte
	for _, part := range []int64{device, file, changed, info.ModTime().UnixNano(), info.Size()} {
		bytes = binary.AppendVarint(bytes, part)
	}
	return "r_" + base64.RawURLEncoding.EncodeToString(bytes)
}
