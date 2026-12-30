package protocol_test

import (
	"bytes"
	"encoding/base64"
	"errors"
	"io"
	"testing"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/protocoltest"
	"github.com/tjdraper/transom/Runner/internal/rope"
)

func TestFramingTable(t *testing.T) {
	var table struct {
		Description string `json:"description"`
		Limit       int    `json:"limit"`
		Cases       []struct {
			Name     string   `json:"name"`
			Pieces   [][]byte `json:"pieces"`
			Messages []string `json:"messages"`
			Refused  bool     `json:"refused"`
		} `json:"cases"`
	}
	protocoltest.Table(t, "framing.json", &table)
	for _, test := range table.Cases {
		t.Run(test.Name, func(t *testing.T) {
			wire := bytes.NewReader(bytes.Join(test.Pieces, nil))
			for _, want := range test.Messages {
				got, err := protocol.ReadMessage(wire, table.Limit)
				if err != nil || string(got) != want {
					t.Fatalf("got %q, %v, want %q", got, err, want)
				}
				if _, err := protocol.DecodeEnvelope(got); err != nil {
					t.Fatal(err)
				}
			}
			body, err := protocol.ReadMessage(wire, table.Limit)
			if err == nil {
				_, err = protocol.DecodeEnvelope(body)
			}
			isIncomplete := errors.Is(err, io.EOF) || errors.Is(err, io.ErrUnexpectedEOF)
			if err == nil || isIncomplete == test.Refused {
				t.Errorf("refused should be %t: %v", test.Refused, err)
			}
		})
	}
}

func TestChangesTable(t *testing.T) {
	var table struct {
		Description string `json:"description"`
		Cases       []struct {
			Name    string              `json:"name"`
			Text    string              `json:"text"`
			Steps   [][]protocol.Change `json:"steps"`
			Result  string              `json:"result"`
			Refused bool                `json:"refused"`
		} `json:"cases"`
	}
	protocoltest.Table(t, "changes.json", &table)
	for _, test := range table.Cases {
		t.Run(test.Name, func(t *testing.T) {
			text := rope.New(test.Text)
			var composed []protocol.Change
			var err error
			for _, changes := range test.Steps {
				if text, err = protocol.Apply(text, changes); err != nil {
					break
				}
				composed = protocol.Compose(composed, changes)
			}
			if test.Refused {
				if err == nil {
					t.Fatal("the changes should be refused")
				}
				return
			}
			if err != nil || text.String() != test.Result {
				t.Fatalf("got %q, %v, want %q", text.String(), err, test.Result)
			}
			if once, err := protocol.Apply(rope.New(test.Text), composed); err != nil || once.String() != test.Result {
				t.Errorf("joined into %v, got %q, %v, want %q", composed, once.String(), err, test.Result)
			}
		})
	}
}

func TestSigningTable(t *testing.T) {
	var table struct {
		Description   string `json:"description"`
		PublicKey     []byte `json:"publicKey"`
		PublicKeyHash string `json:"publicKeyHash"`
		Signed        string `json:"signed"`
		Cases         []struct {
			Name      string `json:"name"`
			KeyHash   string `json:"keyHash"`
			DeviceID  string `json:"deviceId"`
			Nonce     string `json:"nonce"`
			Signature []byte `json:"signature"`
			Accepted  bool   `json:"accepted"`
		} `json:"cases"`
	}
	protocoltest.Table(t, "signing.json", &table)
	if got := protocol.KeyHash(table.PublicKey); got != table.PublicKeyHash {
		t.Errorf("the key's hash is %s, not %s", got, table.PublicKeyHash)
	}
	for _, test := range table.Cases {
		text := protocol.SignInText(test.KeyHash, test.DeviceID, test.Nonce)
		if test.Accepted && string(text) != table.Signed {
			t.Errorf("%s: signs %q, not %q", test.Name, text, table.Signed)
		}
		if got := protocol.VerifySignIn(table.PublicKey, text, test.Signature); got != test.Accepted {
			t.Errorf("%s: accepted is %t", test.Name, got)
		}
	}
	if protocol.VerifySignIn(nil, []byte(table.Signed), table.Cases[0].Signature) {
		t.Error("accepted with no key")
	}
}

func TestPairingCodeTable(t *testing.T) {
	var table struct {
		Description string `json:"description"`
		Cases       []struct {
			Name    string                `json:"name"`
			Code    string                `json:"code"`
			Holds   *protocol.PairingCode `json:"holds"`
			Refused bool                  `json:"refused"`
		} `json:"cases"`
	}
	protocoltest.Table(t, "pairing-code.json", &table)
	for _, test := range table.Cases {
		t.Run(test.Name, func(t *testing.T) {
			got, err := protocol.DecodePairingCode(test.Code)
			if test.Refused {
				if !errors.Is(err, protocol.ErrBadPairingCode) {
					t.Fatalf("got %v, want a refusal", err)
				}
				return
			}
			if err != nil {
				t.Fatal(err)
			}
			encoded, err := got.Encode()
			if err != nil {
				t.Fatal(err)
			}
			want, err := test.Holds.Encode()
			if err != nil {
				t.Fatal(err)
			}
			if encoded != want {
				t.Errorf("got %+v, want %+v", got, *test.Holds)
			}
		})
	}
}

func TestKeyHashIsStandardBase64(t *testing.T) {
	hash, err := base64.StdEncoding.DecodeString(protocol.KeyHash([]byte("key")))
	if err != nil || len(hash) != 32 {
		t.Errorf("got %d bytes, %v", len(hash), err)
	}
}
