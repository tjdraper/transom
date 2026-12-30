package files

import (
	"context"
	"encoding/json"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"unicode/utf8"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// lookAtMost leaves room for the rest of the message.
const lookAtMost = protocol.MaxMessageSize - 1<<10

// Look says what's at a path, and what's in it when it's a folder, for a client to copy.
func (f *Files) Look(ctx context.Context, path string) (protocol.LookResult, *protocol.Error) {
	if !isUsable(path) {
		return protocol.LookResult{}, protocol.InvalidParams()
	}
	path = filepath.Clean(path)
	return access.Read(ctx, f.access, path, func() (protocol.LookResult, error) {
		info, err := os.Lstat(path)
		if err != nil {
			return protocol.LookResult{}, err //nolint:wrapcheck // Refusal reads it.
		}
		details, err := detailsOf(path, info)
		if err != nil {
			return protocol.LookResult{}, err
		}
		result := protocol.LookResult{Details: details}
		if info.IsDir() {
			result.Entries, err = f.lookIn(path)
		} else if !utf8.ValidString(details.Target) {
			err = protocol.Unreadable("wrongKind", "What the link leads to isn't text.")
		}
		return result, err
	})
}

func (f *Files) lookIn(folder string) ([]protocol.NamedDetails, error) {
	found, err := os.ReadDir(folder)
	if err != nil {
		return nil, err //nolint:wrapcheck // The same.
	}
	entries := make([]protocol.NamedDetails, 0, len(found))
	size := 0
	for _, item := range found {
		if IsPartial(item.Name()) {
			continue
		}
		entry := protocol.NamedDetails{Name: item.Name()}
		info, err := item.Info()
		if err == nil {
			entry.Details, err = detailsOf(filepath.Join(folder, item.Name()), info)
		}
		if err != nil {
			entry.Details = protocol.Details{Kind: "other"}
			entry.Error = f.access.Refusal(filepath.Join(folder, item.Name()), err)
		}
		if !utf8.ValidString(entry.Name) || !utf8.ValidString(entry.Target) {
			entry.Name = strings.ToValidUTF8(entry.Name, "\uFFFD")
			entry.Target = strings.ToValidUTF8(entry.Target, "\uFFFD")
			entry.Unusable = true
		}
		// Names and links can be any length, so only encoding one tells its size.
		encoded, err := json.Marshal(entry)
		if err != nil {
			return nil, err //nolint:wrapcheck // The same.
		}
		if size += len(encoded) + 1; size > lookAtMost {
			return nil, protocol.Unreadable("tooLarge", "There's too much in the folder to list.")
		}
		entries = append(entries, entry)
	}
	return entries, nil
}

func detailsOf(path string, info fs.FileInfo) (protocol.Details, error) {
	details := protocol.Details{Kind: "other", Revision: RevisionOf(info)}
	switch mode := info.Mode(); {
	case mode.IsRegular():
		size, modified := info.Size(), info.ModTime().UTC()
		details.Kind, details.Size, details.ModifiedAt = "file", &size, &modified
		details.Executable = mode&0o100 != 0
	case mode.IsDir():
		details.Kind = "folder"
	case mode&fs.ModeSymlink != 0:
		target, err := os.Readlink(path)
		if err != nil {
			return protocol.Details{}, err //nolint:wrapcheck // The same.
		}
		details.Kind, details.Target = "link", target
	}
	return details, nil
}
