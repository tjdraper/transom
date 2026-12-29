// Package privatefiles writes files that only their user can read, and reads them back. None of its
// errors holds a path, since they end up in the log.
package privatefiles

import (
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"time"
)

// Write leaves either the old file or the new one, even if the power goes out.
func Write(path string, contents []byte) error {
	// CreateTemp makes a file only its user can read.
	next, err := os.CreateTemp(filepath.Dir(path), "."+filepath.Base(path)+"-*")
	if err != nil {
		return withoutPath(err)
	}
	_, err = next.Write(contents)
	if err == nil {
		err = next.Sync()
	}
	if closed := next.Close(); err == nil {
		err = closed
	}
	if err == nil {
		err = os.Rename(next.Name(), path)
	}
	if err != nil {
		_ = os.Remove(next.Name())
		return withoutPath(err)
	}
	folder, err := os.Open(filepath.Dir(path))
	if err != nil {
		return withoutPath(err)
	}
	defer func() { _ = folder.Close() }()
	return withoutPath(folder.Sync())
}

// WriteJSON is Write, for a value.
func WriteJSON(path string, value any) error {
	text, err := json.MarshalIndent(value, "", "  ")
	if err != nil {
		return fmt.Errorf("encoding: %w", err)
	}
	return Write(path, append(text, '\n'))
}

// ReadJSON reads what WriteJSON wrote, or nothing when there's no file. A file that can't be
// understood is set aside rather than written over, and read as nothing.
func ReadJSON[Value any](path string) (value Value, wasDamaged bool, err error) {
	var none Value
	text, err := os.ReadFile(path) //nolint:gosec // G304: a file of Transom's own.
	if errors.Is(err, fs.ErrNotExist) {
		return none, false, nil
	}
	if err != nil {
		return none, false, withoutPath(err)
	}
	if json.Unmarshal(text, &value) == nil {
		return value, false, nil
	}
	if err := os.Rename(path, fmt.Sprintf("%s.damaged-%d", path, time.Now().Unix())); err != nil {
		return none, true, fmt.Errorf("setting aside a damaged file: %w", withoutPath(err))
	}
	return none, true, nil
}

func withoutPath(err error) error {
	var path *fs.PathError
	var link *os.LinkError
	switch {
	case errors.As(err, &path):
		return path.Err
	case errors.As(err, &link):
		return link.Err
	default:
		return err
	}
}
