// Package editorconfig finds the .editorconfig files that apply to a file, and hears when they change.
// The core parses them.
package editorconfig

import (
	"context"
	"io"
	"os"
	"path/filepath"
	"strings"
	"syscall"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/textencoding"
)

const (
	name = ".editorconfig"

	// largestFile is the most one of them can hold and still be read.
	largestFile = 256 << 10

	// largestTogether keeps the answer within one message, however much the text grows as JSON.
	largestTogether = 2 << 20
)

// Reader reads the .editorconfig files of any folder.
type Reader struct {
	Access *access.Access
}

// Read answers editorConfig/read for the file at path, which needn't exist. The nearest comes first.
func (r *Reader) Read(ctx context.Context, path string) (protocol.EditorConfigFiles, *protocol.Error) {
	found := protocol.EditorConfigFiles{Files: []protocol.EditorConfigFile{}}
	if !isUsable(path) {
		return found, protocol.InvalidParams()
	}
	path = filepath.Clean(path)
	room := largestTogether
	// Once macOS is asking about a folder, each further file there would wait for the answer in turn.
	asking := map[string]bool{}
	for folder := filepath.Dir(path); ; folder = filepath.Dir(folder) {
		candidate := filepath.Join(folder, name)
		// A folder above the project, or a link, mustn't bring up a question the file itself wouldn't.
		if !r.Access.AsksMore(candidate, path) {
			text, refusal := r.textOf(ctx, candidate, asking)
			if ctx.Err() != nil {
				return found, protocol.Cancelled()
			}
			if refusal == nil && text != nil && len(*text) <= room {
				room -= len(*text)
				found.Files = append(found.Files, protocol.EditorConfigFile{Path: candidate, Text: *text})
			}
		}
		if folder == filepath.Dir(folder) {
			return found, nil
		}
	}
}

func isUsable(path string) bool {
	return filepath.IsAbs(path) && !strings.ContainsRune(path, 0)
}

// textOf is nil for a file that's left out.
func (r *Reader) textOf(ctx context.Context, path string, asking map[string]bool) (*string, *protocol.Error) {
	guarded := r.Access.GuardedFolder(path)
	if asking[guarded] {
		return nil, nil
	}
	text, refusal := access.Read(ctx, r.Access, path, func() (*string, error) { return readText(path), nil })
	if refusal != nil && guarded != "" {
		asking[guarded] = true
	}
	return text, refusal
}

func readText(path string) *string {
	// Opening some devices does something, so only an ordinary file is opened.
	if info, err := os.Stat(path); err != nil || !info.Mode().IsRegular() {
		return nil
	}
	// Without O_NONBLOCK, a pipe put there since would hold this up until someone wrote to it.
	file, err := os.OpenFile(path, os.O_RDONLY|syscall.O_NONBLOCK, 0) //nolint:gosec // G304: a client can read any file its user can.
	if err != nil {
		return nil
	}
	defer func() { _ = file.Close() }()
	if info, err := file.Stat(); err != nil || !info.Mode().IsRegular() {
		return nil
	}
	data, err := io.ReadAll(io.LimitReader(file, largestFile+1))
	if err != nil || len(data) > largestFile {
		return nil
	}
	text, _, isText := textencoding.DecodeBytes(data)
	if !isText {
		return nil
	}
	return &text
}
