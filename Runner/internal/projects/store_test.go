package projects

import (
	"log/slog"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

func load(t *testing.T, data string) *Store {
	t.Helper()
	store, err := Load(Options{DataFolder: data, Access: access.New("/home/sam"), Watcher: watching.New(), Log: slog.New(slog.DiscardHandler)})
	if err != nil {
		t.Fatal(err)
	}
	return store
}

func TestProjectsOutliveTheRunner(t *testing.T) {
	// Arrange
	data, folder := t.TempDir(), t.TempDir()
	added, refusal := load(t, data).Add(t.Context(), folder)
	if refusal != nil {
		t.Fatal(refusal)
	}

	// Act
	list := load(t, data).List(t.Context())

	// Assert
	if len(list) != 1 || list[0] != added {
		t.Errorf("got %+v, want %+v", list, added)
	}
	info, err := os.Stat(filepath.Join(data, "projects.json"))
	if err != nil || info.Mode().Perm() != 0o600 {
		t.Errorf("the list's file is %v, %v", info, err)
	}
}

func TestADamagedListIsSetAsideAndNotLost(t *testing.T) {
	// Arrange
	data := t.TempDir()
	if err := os.WriteFile(filepath.Join(data, "projects.json"), []byte(`{"projects": [{"id"`), 0o600); err != nil {
		t.Fatal(err)
	}

	// Act
	store := load(t, data)
	_, refusal := store.Add(t.Context(), t.TempDir())

	// Assert
	if refusal != nil {
		t.Fatal(refusal)
	}
	aside, err := filepath.Glob(filepath.Join(data, "projects.json.damaged-*"))
	if err != nil || len(aside) != 1 {
		t.Fatalf("got %v, %v", aside, err)
	}
	text, err := os.ReadFile(aside[0])
	if err != nil || string(text) != `{"projects": [{"id"` {
		t.Errorf("it holds %q, %v", text, err)
	}
}

func TestTheListChangesOnlyOnceItIsWritten(t *testing.T) {
	// Arrange
	store := load(t, filepath.Join(t.TempDir(), "gone"))

	// Act
	_, refusal := store.Add(t.Context(), t.TempDir())

	// Assert
	if refusal == nil || len(store.List(t.Context())) != 0 {
		t.Errorf("got %v, with %v", refusal, store.List(t.Context()))
	}
}

func TestOnlyAFolderCanBeAProject(t *testing.T) {
	// Arrange
	folder := t.TempDir()
	file := filepath.Join(folder, "a")
	if err := os.WriteFile(file, nil, 0o600); err != nil {
		t.Fatal(err)
	}
	store := load(t, t.TempDir())
	for path, code := range map[string]protocol.Code{
		file: protocol.CodeUnreadable, filepath.Join(folder, "gone"): protocol.CodeNotFound, "shop": protocol.CodeInvalidParams,
	} {
		// Act
		_, refusal := store.Add(t.Context(), path)

		// Assert
		if refusal == nil || refusal.Code != code {
			t.Errorf("%s got %v, want %v", path, refusal, code)
		}
	}
}

func TestOneFolderIsOneProjectHoweverItIsSpelled(t *testing.T) {
	// Arrange
	folder := t.TempDir()
	if err := os.Mkdir(filepath.Join(folder, "Shop"), 0o700); err != nil {
		t.Fatal(err)
	}
	spellings := []string{"Shop/", "Shop/../Shop"}
	if _, err := os.Stat(filepath.Join(folder, "shop")); err == nil {
		spellings = append(spellings, "shop", "SHOP")
	}
	store := load(t, t.TempDir())
	first, refusal := store.Add(t.Context(), filepath.Join(folder, "Shop"))
	if refusal != nil {
		t.Fatal(refusal)
	}
	for _, spelling := range spellings {
		// Act
		again, refusal := store.Add(t.Context(), folder+"/"+spelling)

		// Assert
		if refusal != nil || again.ProjectID != first.ProjectID || !strings.HasSuffix(again.Path, "/Shop") {
			t.Errorf("%s got %+v, %v", spelling, again, refusal)
		}
	}
}
