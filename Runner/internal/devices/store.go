// Package devices keeps the devices paired with the runner.
package devices

import (
	"crypto/rand"
	"errors"
	"fmt"
	"log/slog"
	"path/filepath"
	"slices"
	"sync"
	"time"

	"github.com/tjdraper/transom/Runner/internal/privatefiles"
	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// Device is a paired device.
type Device struct {
	ID       string `json:"id"`
	Name     string `json:"name"`
	Kind     string `json:"kind"`
	Platform string `json:"platform"`
	// PublicKey is in its uncompressed X9.63 form.
	PublicKey  []byte    `json:"publicKey"`
	PairedAt   time.Time `json:"pairedAt"`
	LastSeenAt time.Time `json:"lastSeenAt"`
}

// ErrUnknown is returned for a device that isn't paired, or was revoked.
var ErrUnknown = errors.New("there's no such device")

type savedFile struct {
	Devices []Device `json:"devices"`
}

// Store is every paired device, kept in the runner's data folder.
type Store struct {
	file string
	log  *slog.Logger

	mu      sync.Mutex
	devices []Device
}

// Load reads the devices. A list that can't be understood is set aside, and every device then has to
// pair again.
func Load(dataFolder string, log *slog.Logger) (*Store, error) {
	s := &Store{file: filepath.Join(dataFolder, "devices.json"), log: log}
	saved, wasDamaged, err := privatefiles.ReadJSON[savedFile](s.file)
	if err != nil {
		return nil, fmt.Errorf("reading the paired devices: %w", err)
	}
	if wasDamaged {
		log.Error("the list of paired devices was damaged, so it was set aside")
	}
	s.devices = saved.Devices
	return s, nil
}

// Add pairs a device.
func (s *Store) Add(device protocol.NewDevice, publicKey []byte) (Device, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	now := time.Now().UTC().Truncate(time.Second)
	added := Device{
		ID: "d_" + rand.Text()[:16], Name: device.Name, Kind: device.Kind, Platform: device.Platform,
		PublicKey: publicKey, PairedAt: now, LastSeenAt: now,
	}
	if err := s.save(append(slices.Clone(s.devices), added)); err != nil {
		return Device{}, err
	}
	return added, nil
}

// Find looks a device up by its ID.
func (s *Store) Find(id string) (Device, bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	index := s.index(id)
	if index < 0 {
		return Device{}, false
	}
	return s.devices[index], true
}

// List is every device, in the order they were paired.
func (s *Store) List() []Device {
	s.mu.Lock()
	defer s.mu.Unlock()
	return slices.Clone(s.devices)
}

// Seen notes that a device is connected now. One that was revoked meanwhile stays so.
func (s *Store) Seen(id string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	index := s.index(id)
	if index < 0 {
		return
	}
	devices := slices.Clone(s.devices)
	devices[index].LastSeenAt = time.Now().UTC().Truncate(time.Second)
	if err := s.save(devices); err != nil {
		s.log.Error("when a device was last seen couldn't be written", "error", err)
	}
}

// Revoke forgets a device.
func (s *Store) Revoke(id string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	index := s.index(id)
	if index < 0 {
		return ErrUnknown
	}
	return s.save(slices.Delete(slices.Clone(s.devices), index, index+1))
}

// index needs the lock.
func (s *Store) index(id string) int {
	return slices.IndexFunc(s.devices, func(d Device) bool { return d.ID == id })
}

// save needs the lock. It changes nothing when the new list can't be written.
func (s *Store) save(devices []Device) error {
	if err := privatefiles.WriteJSON(s.file, savedFile{Devices: devices}); err != nil {
		return fmt.Errorf("writing the paired devices: %w", err)
	}
	s.devices = devices
	return nil
}
