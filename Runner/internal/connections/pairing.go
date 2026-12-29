package connections

import (
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"encoding/base64"
	"errors"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/tjdraper/transom/Runner/internal/devices"
	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// longestName is the most characters a device can call itself.
const longestName = 100

func setListeners(ctx context.Context, client *connection, asked *protocol.SetListeners) (protocol.Empty, *protocol.Error) {
	return protocol.Empty{}, client.server.Network.Choose(ctx, asked.Addresses)
}

func openPairing(ctx context.Context, client *connection, asked *protocol.OpenPairing) (protocol.OpenPairingResult, *protocol.Error) {
	server := client.server
	addresses := server.Network.Reachable()
	if len(addresses) == 0 {
		return protocol.OpenPairingResult{}, protocol.NotListening()
	}
	if refusal := server.Presence.Prove(ctx, asked.Presence); refusal != nil {
		return protocol.OpenPairingResult{}, refusal
	}
	if ctx.Err() != nil {
		return protocol.OpenPairingResult{}, protocol.Cancelled()
	}
	window := server.windows.Open(client)
	code, err := protocol.PairingCode{
		Name: server.Runner.Name, Addresses: addresses, KeyHash: server.keyHash(), Token: window.Token, ExpiresAt: window.ExpiresAt,
	}.Encode()
	if err != nil {
		server.windows.Close(window.ID)
		return protocol.OpenPairingResult{}, protocol.Failed()
	}
	server.Log.Info("a pairing window opened")
	return protocol.OpenPairingResult{PairingID: window.ID, Code: code, ExpiresAt: window.ExpiresAt}, nil
}

func closePairing(_ context.Context, client *connection, asked *protocol.ClosePairing) (protocol.Empty, *protocol.Error) {
	client.server.windows.Close(asked.PairingID)
	return protocol.Empty{}, nil
}

func setPairingPassword(ctx context.Context, client *connection, asked *protocol.SetPairingPassword) (protocol.Empty, *protocol.Error) {
	return protocol.Empty{}, client.server.Presence.Change(ctx, asked.Old, asked.New)
}

// pair takes a new device that has the open window's token.
func (c *connection) pair(envelope protocol.Envelope) (protocol.PairResult, *protocol.Error) {
	server := c.server
	if wait := server.gate.MayPair(c.visit.address); wait > 0 {
		return protocol.PairResult{}, protocol.RateLimited(wait)
	}
	params, refusal := readParams(envelope)
	if refusal != nil {
		return protocol.PairResult{}, refusal
	}
	asked, ok := params.(*protocol.Pair)
	if !ok {
		return protocol.PairResult{}, protocol.Failed()
	}
	if !server.windows.Fits(asked.Token) {
		return protocol.PairResult{}, c.refusePairing()
	}
	// A device that made a mistake can try again, so the token isn't used up by one.
	publicKey, err := base64.StdEncoding.DecodeString(asked.PublicKey)
	if err != nil || !isP256(publicKey) || !isName(asked.Device.Name) || !isName(asked.Device.Kind) || !isName(asked.Device.Platform) {
		return protocol.PairResult{}, protocol.InvalidParams()
	}
	window, ok := server.windows.Use(asked.Token)
	if !ok {
		return protocol.PairResult{}, c.refusePairing()
	}
	device, err := server.Devices.Add(asked.Device, publicKey)
	if err != nil {
		server.Log.Error("a device couldn't be paired", "error", err)
		return protocol.PairResult{}, protocol.Failed()
	}
	server.Log.Info("a device was paired", "kind", knownKind(device.Kind))
	if opener, ok := window.Opener.(*connection); ok {
		opener.notify("pairing/completed", protocol.PairingCompleted{PairingID: window.ID, Device: described(device)})
	}
	return protocol.PairResult{DeviceID: device.ID}, nil
}

func (c *connection) refusePairing() *protocol.Error {
	c.server.gate.PairingFailed(c.visit.address)
	c.server.Log.Warn("refused a device that tried to pair")
	return protocol.PairingRefused()
}

func isP256(publicKey []byte) bool {
	_, err := ecdsa.ParseUncompressedPublicKey(elliptic.P256(), publicKey)
	return err == nil
}

// isName refuses what could write over a terminal's own text when it's shown there.
func isName(text string) bool {
	return strings.TrimSpace(text) != "" && utf8.RuneCountInString(text) <= longestName &&
		!strings.ContainsFunc(text, func(r rune) bool { return !unicode.IsPrint(r) })
}

func described(device devices.Device) protocol.Device {
	return protocol.Device{
		DeviceID: device.ID, Name: device.Name, Kind: device.Kind, Platform: device.Platform,
		PairedAt: device.PairedAt, LastSeenAt: device.LastSeenAt,
	}
}

func listDevices(_ context.Context, client *connection, _ *protocol.Empty) (protocol.DeviceList, *protocol.Error) {
	server := client.server
	connected := map[string]bool{}
	server.mu.Lock()
	for other := range server.open {
		if !other.isLocal() && other.signedIn.Load() {
			connected[other.visit.device] = true
		}
	}
	server.mu.Unlock()
	list := protocol.DeviceList{Devices: []protocol.Device{}}
	for _, device := range server.Devices.List() {
		shown := described(device)
		if connected[device.ID] {
			shown.LastSeenAt = time.Now().UTC().Truncate(time.Second)
		}
		shown.Current = !client.isLocal() && client.visit.device == device.ID
		list.Devices = append(list.Devices, shown)
	}
	return list, nil
}

func revokeDevice(_ context.Context, client *connection, asked *protocol.RevokeDevice) (protocol.Empty, *protocol.Error) {
	server := client.server
	err := server.Devices.Revoke(asked.DeviceID)
	if errors.Is(err, devices.ErrUnknown) {
		return protocol.Empty{}, protocol.NotFound("device", "There's no such device.")
	}
	if err != nil {
		server.Log.Error("a device couldn't be revoked", "error", err)
		return protocol.Empty{}, protocol.Failed()
	}
	closed := 0
	server.mu.Lock()
	for other := range server.open {
		if !other.isLocal() && other.visit.device == asked.DeviceID {
			other.end("revoked")
			closed++
		}
	}
	server.mu.Unlock()
	server.Log.Info("a device was revoked", "connections", closed)
	return protocol.Empty{}, nil
}
