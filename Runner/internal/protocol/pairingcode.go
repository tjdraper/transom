package protocol

import (
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"time"
)

const pairingCodePrefix = "transom-pair-1."

// PairingCode is what a new device needs to find a runner, check its key, and pair.
type PairingCode struct {
	Name      string    `json:"name"`
	Addresses []string  `json:"addresses"`
	KeyHash   string    `json:"keyHash"`
	Token     string    `json:"token"`
	ExpiresAt time.Time `json:"expiresAt"`
}

// ErrBadPairingCode is returned for text that isn't a whole pairing code.
var ErrBadPairingCode = errors.New("not a pairing code")

// Encode writes the code as the text a person copies, or scans.
func (c PairingCode) Encode() (string, error) {
	body, err := json.Marshal(c)
	if err != nil {
		return "", fmt.Errorf("encoding a pairing code: %w", err)
	}
	return pairingCodePrefix + base64.RawURLEncoding.EncodeToString(body), nil
}

// DecodePairingCode reads a code, with any space around it left out.
func DecodePairingCode(text string) (PairingCode, error) {
	encoded, ok := strings.CutPrefix(strings.TrimSpace(text), pairingCodePrefix)
	if !ok {
		return PairingCode{}, ErrBadPairingCode
	}
	body, err := base64.RawURLEncoding.DecodeString(encoded)
	if err != nil {
		return PairingCode{}, ErrBadPairingCode
	}
	var code PairingCode
	if err := json.Unmarshal(body, &code); err != nil {
		return PairingCode{}, ErrBadPairingCode
	}
	keyHash, err := base64.StdEncoding.DecodeString(code.KeyHash)
	if err != nil || len(keyHash) != 32 || code.Token == "" || len(code.Addresses) == 0 || code.ExpiresAt.IsZero() {
		return PairingCode{}, ErrBadPairingCode
	}
	return code, nil
}
