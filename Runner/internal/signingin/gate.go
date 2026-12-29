// Package signingin decides whether a device may sign in (Protocol/spec.md §4).
package signingin

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"fmt"
	"net/netip"
	"time"

	"github.com/tjdraper/transom/Runner/internal/devices"
	"github.com/tjdraper/transom/Runner/internal/limiting"
	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// Gate checks signatures, and limits failures by address and by device.
type Gate struct {
	devices   *devices.Store
	addresses *limiting.Limiter
	ids       *limiting.Limiter
	// madeUpKey is checked for an unknown device, so the time taken doesn't tell which are paired.
	madeUpKey []byte
}

// NewGate makes a gate for these devices.
func NewGate(paired *devices.Store) (*Gate, error) {
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return nil, fmt.Errorf("making up a key: %w", err)
	}
	public, err := key.PublicKey.Bytes()
	if err != nil {
		return nil, fmt.Errorf("making up a key: %w", err)
	}
	return &Gate{devices: paired, addresses: limiting.New(), ids: limiting.New(), madeUpKey: public}, nil
}

// SignIn takes a good signature from a paired device even past a limit, since devices can share an
// address, and nobody should be able to lock one out.
func (g *Gate) SignIn(address netip.Addr, keyHash, nonce, deviceID string, signature []byte) (devices.Device, *protocol.Error) {
	device, isPaired := g.devices.Find(deviceID)
	key := g.madeUpKey
	if isPaired {
		key = device.PublicKey
	}
	isRight := protocol.VerifySignIn(key, protocol.SignInText(keyHash, deviceID, nonce), signature)
	if isRight && isPaired {
		return device, nil
	}
	if wait := max(g.addresses.Wait(Block(address)), g.ids.Wait(deviceID)); wait > 0 {
		return devices.Device{}, protocol.RateLimited(wait)
	}
	g.addresses.Failed(Block(address))
	g.ids.Failed(deviceID)
	return devices.Device{}, protocol.SignInFailed()
}

// MayPair is how long an address has to wait before it can pair, or zero.
func (g *Gate) MayPair(address netip.Addr) time.Duration {
	return g.addresses.Wait(Block(address))
}

// PairingFailed counts against an address.
func (g *Gate) PairingFailed(address netip.Addr) {
	g.addresses.Failed(Block(address))
}

// Block is what an address is counted by. One computer usually has a whole /64 of IPv6 addresses.
func Block(address netip.Addr) string {
	address = address.Unmap().WithZone("")
	if address.Is6() {
		if prefix, err := address.Prefix(64); err == nil {
			return prefix.String()
		}
	}
	return address.String()
}
