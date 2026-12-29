package journal

import (
	"errors"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

func open(t *testing.T, path string) (opened *Journal, records []string, isDamaged bool) {
	t.Helper()
	opened, isDamaged, err := Open(path, func(record []byte) error {
		if string(record) == "unknown" {
			return errors.New("this build can't read it")
		}
		records = append(records, string(record))
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = opened.Close() })
	return opened, records, isDamaged
}

func add(t *testing.T, to *Journal, records ...string) {
	t.Helper()
	for _, record := range records {
		if err := to.Add([]byte(record), true); err != nil {
			t.Fatal(err)
		}
	}
}

func asides(t *testing.T, path string) int {
	t.Helper()
	found, err := filepath.Glob(path + ".damaged-*")
	if err != nil {
		t.Fatal(err)
	}
	return len(found)
}

func TestALastRecordCutAnywhereIsDroppedAndTheRestKept(t *testing.T) {
	path := filepath.Join(t.TempDir(), "journal")
	written, _, _ := open(t, path)
	add(t, written, "one", "two", "three")
	whole, err := os.ReadFile(path) //nolint:gosec // G304: the test's own file.
	if err != nil {
		t.Fatal(err)
	}
	for size := len(whole) - headerSize - len("three"); size < len(whole); size++ {
		// Arrange
		if err := os.WriteFile(path, whole[:size], 0o600); err != nil { //nolint:gosec // G703: the same.
			t.Fatal(err)
		}

		// Act
		reopened, records, isDamaged := open(t, path)
		add(t, reopened, "four")
		_, after, _ := open(t, path)

		// Assert
		if isDamaged || !slices.Equal(records, []string{"one", "two"}) || !slices.Equal(after, []string{"one", "two", "four"}) {
			t.Errorf("cut to %d bytes, it had %q, then %q, damaged %t", size, records, after, isDamaged)
		}
	}
	if asides(t, path) != 0 {
		t.Error("a record that was only cut short was set aside")
	}
}

func TestADamagedJournalIsCopiedAsideBeforeItIsCut(t *testing.T) {
	for name, damage := range map[string]func([]byte) []byte{
		"a flipped bit": func(b []byte) []byte { b[headerSize+4+headerSize] ^= 1; return b },
		"a record from the future": func(b []byte) []byte {
			return slices.Concat(b[:headerSize+3], frame([]byte("unknown")), b[headerSize+3:])
		},
	} {
		t.Run(name, func(t *testing.T) {
			// Arrange
			path := filepath.Join(t.TempDir(), "journal")
			written, _, _ := open(t, path)
			add(t, written, "one", "second", "three")
			whole, err := os.ReadFile(path) //nolint:gosec // G304: the same.
			if err != nil {
				t.Fatal(err)
			}
			if err := os.WriteFile(path, damage(whole), 0o600); err != nil {
				t.Fatal(err)
			}

			// Act
			_, records, isDamaged := open(t, path)

			// Assert
			if !isDamaged || !slices.Equal(records, []string{"one"}) || asides(t, path) != 1 {
				t.Errorf("it had %q, damaged %t, with %d set aside", records, isDamaged, asides(t, path))
			}
		})
	}
}

func TestWritingAfreshKeepsOnlyWhatIsWritten(t *testing.T) {
	// Arrange
	path := filepath.Join(t.TempDir(), "journal")
	written, _, _ := open(t, path)
	for range 9 {
		add(t, written, strings.Repeat("x", 1<<20))
	}
	wasDue := written.IsDueAfresh()

	// Act
	err := written.WriteAfresh(func(add func([]byte) error) error { return add([]byte("all")) })
	add(t, written, "more")
	failed := written.WriteAfresh(func(func([]byte) error) error { return errors.New("no") })
	add(t, written, "still")

	// Assert
	_, records, _ := open(t, path)
	if err != nil || failed == nil || !wasDue || written.IsDueAfresh() || !slices.Equal(records, []string{"all", "more", "still"}) {
		t.Errorf("got %q, %v, %v, due %t then %t", records, err, failed, wasDue, written.IsDueAfresh())
	}
	info, err := os.Stat(path)
	if err != nil || info.Mode().Perm() != 0o600 {
		t.Errorf("others can read it: %v, %v", info.Mode(), err)
	}
}
