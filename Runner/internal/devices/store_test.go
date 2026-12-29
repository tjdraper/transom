package devices

import (
	"errors"
	"log/slog"
	"os"
	"path/filepath"
	"testing"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

func load(t *testing.T, folder string) *Store {
	t.Helper()
	store, err := Load(folder, slog.New(slog.DiscardHandler))
	if err != nil {
		t.Fatal(err)
	}
	return store
}

func TestDevicesStayPairedUntilTheyAreRevoked(t *testing.T) {
	// Arrange
	folder := t.TempDir()
	store := load(t, folder)
	laptop, err := store.Add(protocol.NewDevice{Name: "Laptop", Kind: "app", Platform: "linux"}, []byte("key"))
	if err != nil {
		t.Fatal(err)
	}
	phone, err := store.Add(protocol.NewDevice{Name: "Phone", Kind: "app", Platform: "iOS"}, []byte("other"))
	if err != nil {
		t.Fatal(err)
	}

	// Act
	found, isPaired := load(t, folder).Find(laptop.ID)
	revoked := store.Revoke(laptop.ID)
	store.Seen(laptop.ID)
	again := store.Revoke(laptop.ID)
	left := load(t, folder).List()

	// Assert
	if !isPaired || found.Name != "Laptop" || string(found.PublicKey) != "key" {
		t.Errorf("after a restart, got %+v, %v", found, isPaired)
	}
	if revoked != nil || !errors.Is(again, ErrUnknown) {
		t.Errorf("revoking got %v, then %v", revoked, again)
	}
	if len(left) != 1 || left[0].ID != phone.ID {
		t.Errorf("after revoking, got %+v", left)
	}
}

func TestADeviceThatCannotBeRevokedOnDiskIsNotForgotten(t *testing.T) {
	// Arrange
	folder := filepath.Join(t.TempDir(), "runner")
	if err := os.Mkdir(folder, 0o700); err != nil {
		t.Fatal(err)
	}
	store := load(t, folder)
	device, err := store.Add(protocol.NewDevice{Name: "Laptop"}, nil)
	if err != nil {
		t.Fatal(err)
	}
	if err := os.RemoveAll(folder); err != nil {
		t.Fatal(err)
	}

	// Act
	err = store.Revoke(device.ID)

	// Assert
	if err == nil {
		t.Error("it said the device was revoked, and a restart would bring it back")
	}
}
