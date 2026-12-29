package watching

import (
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestAFileIsHeardOfHoweverItChanges(t *testing.T) {
	// Arrange
	folder := filepath.Join(t.TempDir(), "above", "folder")
	path := filepath.Join(folder, "notes.txt")
	if err := os.MkdirAll(folder, 0o700); err != nil {
		t.Fatal(err)
	}
	heard := make(chan struct{}, 100)
	watcher := New()
	stop := watcher.File(path, func() { heard <- struct{}{} }, func(err error) { t.Error(err) })
	write := func(path string) error { return os.WriteFile(path, []byte(time.Now().String()), 0o600) }
	steps := []struct {
		name string
		do   func() error
	}{
		{"nothing yet", func() error { return nil }},
		{"made", func() error { return write(path) }},
		{"written in place", func() error { return write(path) }},
		{"replaced", func() error {
			if err := write(filepath.Join(filepath.Dir(folder), "next")); err != nil {
				return err
			}
			return os.Rename(filepath.Join(filepath.Dir(folder), "next"), path)
		}},
		{"written in place after that", func() error { return write(path) }},
		{"deleted", func() error { return os.Remove(path) }},
		{"deleted with the folders above it", func() error { return os.RemoveAll(filepath.Dir(folder)) }},
		{"back again", func() error {
			if err := os.MkdirAll(folder, 0o700); err != nil {
				return err
			}
			return write(path)
		}},
	}
	for _, step := range steps {
		// Act
		if err := step.do(); err != nil {
			t.Fatal(err)
		}

		// Assert
		select {
		case <-heard:
		case <-time.After(5 * time.Second):
			t.Fatalf("%s: nothing was heard", step.name)
		}
		for quiet := false; !quiet; {
			select {
			case <-heard:
			case <-time.After(100 * time.Millisecond):
				quiet = true
			}
		}
	}
	stop()
	for range 100 {
		if !watcher.IsWatching() {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Error("something is still watched")
}
