package files

import (
	"context"
	"crypto/rand"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
)

const (
	partialPrefix = ".transom-"
	partialLetter = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"
	partialLength = 10

	// claimsFolder is in the runner's data folder.
	claimsFolder = "partials"
)

// IsPartial reports whether a path is one the runner writes to before the whole of it is put in place.
func IsPartial(path string) bool {
	random, ok := strings.CutPrefix(filepath.Base(path), partialPrefix)
	return ok && len(random) == partialLength && strings.Trim(random, partialLetter) == ""
}

// PartialIn makes up a path to write to in a folder.
func PartialIn(folder string) string {
	return filepath.Join(folder, partialPrefix+rand.Text()[:partialLength])
}

// claim makes up a path to write to in a folder, and keeps a note of it, so that what a killed runner
// left there is deleted when it next starts. forget is called once nothing is there.
func (f *Files) claim(folder string) (partial string, forget func(), err error) {
	partial = PartialIn(folder)
	if f.claims == "" {
		return partial, func() {}, nil
	}
	if err := os.MkdirAll(f.claims, 0o700); err != nil {
		return "", nil, fmt.Errorf("making the folder of claims: %w", err)
	}
	note := filepath.Join(f.claims, filepath.Base(partial))
	if err := os.WriteFile(note, []byte(partial), 0o600); err != nil {
		return "", nil, fmt.Errorf("writing a claim: %w", err)
	}
	return partial, func() { _ = os.Remove(note) }, nil
}

// Resume deletes what a killed runner left half-written. One on a disk that isn't there now waits for
// the next start.
func (f *Files) Resume(ctx context.Context) {
	notes, err := os.ReadDir(f.claims)
	if err != nil {
		return
	}
	deleted := 0
	for _, entry := range notes {
		if ctx.Err() != nil {
			return
		}
		note := filepath.Join(f.claims, entry.Name())
		text, err := os.ReadFile(note) //nolint:gosec // G304: a file of Transom's own.
		partial := string(text)
		// Only a claim's own name is trusted, so a damaged note can't have anything else deleted.
		if err != nil || !IsPartial(partial) || !filepath.IsAbs(partial) {
			_ = os.Remove(note)
			continue
		}
		if f.access.Reach(ctx, partial) != nil {
			continue
		}
		if _, err := os.Stat(filepath.Dir(partial)); errors.Is(err, fs.ErrNotExist) { //nolint:gosec // G703: the same.
			continue
		}
		if os.RemoveAll(partial) == nil { //nolint:gosec // G703: the same.
			_ = os.Remove(note)
			deleted++
		}
	}
	if deleted > 0 {
		f.log.Info("deleted what a stopped runner left half-written", "count", deleted)
	}
}
