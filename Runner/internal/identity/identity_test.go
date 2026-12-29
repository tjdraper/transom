package identity

import (
	"testing"

	"github.com/tjdraper/transom/Runner/internal/secrets"
)

func TestTheRunnerKeepsItsKey(t *testing.T) {
	// Arrange
	store := secrets.Files{Folder: t.TempDir()}

	// Act
	first, err := Load(store)
	if err != nil {
		t.Fatal(err)
	}
	again, err := Load(store)
	if err != nil {
		t.Fatal(err)
	}
	other, err := Load(secrets.Files{Folder: t.TempDir()})
	if err != nil {
		t.Fatal(err)
	}

	// Assert
	if first.KeyHash != again.KeyHash {
		t.Error("the key changed when it was loaded again")
	}
	if first.KeyHash == other.KeyHash {
		t.Error("two runners have the same key")
	}
}

func TestADamagedKeyIsNeverReplaced(t *testing.T) {
	// Arrange
	store := secrets.Files{Folder: t.TempDir()}
	if err := store.Save(keyName, []byte("damaged")); err != nil {
		t.Fatal(err)
	}

	// Act
	_, err := Load(store)

	// Assert
	if err == nil {
		t.Error("a damaged key was accepted")
	}
	if kept, _ := store.Load(keyName); string(kept) != "damaged" {
		t.Error("the key was replaced")
	}
}
