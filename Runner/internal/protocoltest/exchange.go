// Package protocoltest reads the fixtures in Protocol/fixtures, for tests.
package protocoltest

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// Exchange is one conversation, or several at once, with one runner.
type Exchange struct {
	Description string                `json:"description"`
	Connections map[string]Connection `json:"connections"`
	Steps       []Step                `json:"steps"`
}

// Connection is who's at one end.
type Connection struct {
	Transport   string              `json:"transport"`
	Client      protocol.ClientInfo `json:"client"`
	Interactive bool                `json:"interactive"`
	DeviceID    string              `json:"deviceId"`
	KeyHash     string              `json:"keyHash"`
}

// Step is one thing that happens. Only one field besides On and Malformed is set.
type Step struct {
	On         string          `json:"on"`
	Malformed  bool            `json:"malformed"`
	Client     json.RawMessage `json:"client"`
	Runner     json.RawMessage `json:"runner"`
	Types      *Typing         `json:"types"`
	Saves      *Saving         `json:"saves"`
	Resolves   *Resolving      `json:"resolves"`
	Reverts    *Reverting      `json:"reverts"`
	Scrolls    *Scrolling      `json:"scrolls"`
	Drops      bool            `json:"drops"`
	Connects   bool            `json:"connects"`
	Relaunches bool            `json:"relaunches"`
	Disk       json.RawMessage `json:"disk"`
	LosesData  bool            `json:"losesData"`
	Shows      *Showing        `json:"shows"`
}

// Typing is changes a person makes to the text on screen.
type Typing struct {
	DocumentID string            `json:"documentId"`
	Changes    []protocol.Change `json:"changes"`
}

// Saving is a person saving documents.
type Saving struct {
	DocumentIDs []string `json:"documentIds"`
}

// Resolving is a person settling conflicts.
type Resolving struct {
	DocumentID  string            `json:"documentId"`
	ConflictIDs []string          `json:"conflictIds"`
	Changes     []protocol.Change `json:"changes"`
}

// Reverting is a person throwing unsaved edits away.
type Reverting struct {
	DocumentID string `json:"documentId"`
}

// Scrolling is a person looking at a line.
type Scrolling struct {
	DocumentID string `json:"documentId"`
	Line       int64  `json:"line"`
}

// Showing is what a device must have.
type Showing struct {
	Agreement  protocol.Agreement `json:"agreement"`
	DocumentID string             `json:"documentId"`
	Text       string             `json:"text"`
	Unsaved    bool               `json:"unsaved"`
	Conflicts  []string           `json:"conflicts"`
}

const root = "../../../Protocol/fixtures"

// Exchanges reads every exchange, by its file's name.
func Exchanges(t *testing.T) map[string]Exchange {
	t.Helper()
	paths, err := filepath.Glob(filepath.Join(root, "exchanges", "*.json"))
	if err != nil || len(paths) == 0 {
		t.Fatalf("no exchanges found: %v", err)
	}
	exchanges := map[string]Exchange{}
	for _, path := range paths {
		var exchange Exchange
		decode(t, path, &exchange)
		exchanges[strings.TrimSuffix(filepath.Base(path), ".json")] = exchange
	}
	return exchanges
}

// Table reads a list of cases into value.
func Table(t *testing.T, name string, value any) {
	t.Helper()
	decode(t, filepath.Join(root, name), value)
}

func decode(t *testing.T, path string, value any) {
	t.Helper()
	body, err := os.ReadFile(path) //nolint:gosec // G304: a fixture in this repository.
	if err != nil {
		t.Fatal(err)
	}
	if err := DecodeStrictly(body, value); err != nil {
		t.Fatalf("%s: %v", path, err)
	}
}

// DecodeStrictly refuses a field that value doesn't have.
func DecodeStrictly(body []byte, value any) error {
	decoder := json.NewDecoder(bytes.NewReader(body))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(value); err != nil {
		return fmt.Errorf("decoding: %w", err)
	}
	return nil
}

// Names holds what each made-up value in an exchange stands for, such as {"$": "edit1"}.
type Names map[string]any

// Fill puts values in place of names. A name it hasn't met gets a value of its own.
func (n Names) Fill(t *testing.T, message json.RawMessage) json.RawMessage {
	t.Helper()
	body, err := json.Marshal(n.fill(Value(t, message)))
	if err != nil {
		t.Fatal(err)
	}
	return body
}

func (n Names) fill(value any) any {
	if name, ok := nameIn(value); ok {
		if _, known := n[name]; !known {
			n[name] = "made-up-" + name
		}
		return n[name]
	}
	switch value := value.(type) {
	case map[string]any:
		for key, inner := range value {
			value[key] = n.fill(inner)
		}
	case []any:
		for i, inner := range value {
			value[i] = n.fill(inner)
		}
	}
	return value
}

// Match reports whether got is want, and learns the names it meets for the first time.
func (n Names) Match(want, got any) bool {
	if name, ok := nameIn(want); ok {
		if known, ok := n[name]; ok {
			return reflect.DeepEqual(known, got)
		}
		n[name] = got
		return true
	}
	switch want := want.(type) {
	case map[string]any:
		got, ok := got.(map[string]any)
		if !ok || len(got) != len(want) {
			return false
		}
		for key, inner := range want {
			value, ok := got[key]
			if !ok || !n.Match(inner, value) {
				return false
			}
		}
		return true
	case []any:
		got, ok := got.([]any)
		if !ok || len(got) != len(want) {
			return false
		}
		for i, inner := range want {
			if !n.Match(inner, got[i]) {
				return false
			}
		}
		return true
	default:
		return reflect.DeepEqual(want, got)
	}
}

func nameIn(value any) (string, bool) {
	object, ok := value.(map[string]any)
	if !ok || len(object) != 1 {
		return "", false
	}
	name, ok := object["$"].(string)
	return name, ok
}

// Value decodes a message with its numbers as they're written.
func Value(t *testing.T, message json.RawMessage) any {
	t.Helper()
	decoder := json.NewDecoder(bytes.NewReader(message))
	decoder.UseNumber()
	var value any
	if err := decoder.Decode(&value); err != nil {
		t.Fatal(err)
	}
	return value
}
