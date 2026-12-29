package privatefiles

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestWhatIsWrittenIsReadBackAndIsOnlyItsUsers(t *testing.T) {
	// Arrange
	path := filepath.Join(t.TempDir(), "list.json")

	// Act
	missing, _, missingErr := ReadJSON[[]string](path)
	first := WriteJSON(path, []string{"a"})
	second := WriteJSON(path, []string{"a", "b"})
	got, wasDamaged, err := ReadJSON[[]string](path)

	// Assert
	if missing != nil || missingErr != nil {
		t.Errorf("with no file, got %v, %v", missing, missingErr)
	}
	if first != nil || second != nil || err != nil || wasDamaged || strings.Join(got, "") != "ab" {
		t.Errorf("got %v, %v, %v, %v", got, first, second, err)
	}
	info, err := os.Stat(path)
	if err != nil || info.Mode().Perm() != 0o600 {
		t.Errorf("the file's mode is %v, %v", info.Mode().Perm(), err)
	}
	if left, _ := os.ReadDir(filepath.Dir(path)); len(left) != 1 {
		t.Errorf("%d files are left", len(left))
	}
}

func TestADamagedFileIsSetAside(t *testing.T) {
	// Arrange
	path := filepath.Join(t.TempDir(), "list.json")
	if err := os.WriteFile(path, []byte(`["a", `), 0o600); err != nil {
		t.Fatal(err)
	}

	// Act
	got, wasDamaged, err := ReadJSON[[]string](path)

	// Assert
	if got != nil || !wasDamaged || err != nil {
		t.Errorf("got %v, %v, %v", got, wasDamaged, err)
	}
	aside, _ := filepath.Glob(path + ".damaged-*")
	if len(aside) != 1 {
		t.Errorf("set aside %v", aside)
	}
}

func TestAnErrorHoldsNoPath(t *testing.T) {
	err := Write(filepath.Join(t.TempDir(), "client-work", "list.json"), nil)
	if err == nil || strings.Contains(err.Error(), "client-work") {
		t.Errorf("got %v", err)
	}
}
