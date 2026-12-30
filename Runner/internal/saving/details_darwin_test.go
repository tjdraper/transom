package saving

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/rope"
)

func accessList(t *testing.T, path string) string {
	t.Helper()
	output, err := exec.CommandContext(t.Context(), "ls", "-led", path).Output() //nolint:gosec // G204: the test's own file.
	must(t, err)
	_, list, _ := strings.Cut(string(output), "\n")
	return list
}

func chmod(t *testing.T, arguments ...string) {
	t.Helper()
	must(t, exec.CommandContext(t.Context(), "chmod", arguments...).Run()) //nolint:gosec // G204: the same.
}

func TestReplacingKeepsAnAccessListAndTakesNoneFromTheFolder(t *testing.T) {
	for _, hasOne := range []bool{true, false} {
		// Arrange
		path, _ := fileWith(t, "old\n")
		if hasOne {
			chmod(t, "+a", "staff allow read,execute", path)
		}
		chmod(t, "+a", "everyone allow read,file_inherit", filepath.Dir(path))
		before := accessList(t, path)
		must(t, os.Chtimes(path, time.Time{}, time.Now().Add(-time.Hour)))

		// Act
		_, _, err := Replace(path, rope.New("new\n"), identityAt(t, path), unclaimed)

		// Assert
		must(t, err)
		if after := accessList(t, path); after != before || (after != "") != hasOne {
			t.Errorf("it had %q, and has %q", before, after)
		}
	}
}
