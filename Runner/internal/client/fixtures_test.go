package client

import (
	"encoding/json"
	"fmt"
	"reflect"
	"slices"
	"testing"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/protocoltest"
	"github.com/tjdraper/transom/Runner/internal/rope"
)

// A device in an exchange, with its session and the IDs its requests have in the fixture.
type device struct {
	name    string
	options Options
	session *Session
	ids     map[string]int64
	isHeld  bool
}

func TestExchanges(t *testing.T) {
	for name, exchange := range protocoltest.Exchanges(t) {
		if slices.ContainsFunc(exchange.Steps, func(step protocoltest.Step) bool { return step.Malformed }) {
			continue
		}
		t.Run(name, func(t *testing.T) { play(t, exchange) })
	}
}

func play(t *testing.T, exchange protocoltest.Exchange) {
	names := protocoltest.Names{}
	devices := map[string]*device{}
	for name, connection := range exchange.Connections {
		devices[name] = newDevice(name, connection)
	}
	for i, step := range exchange.Steps {
		if step.Disk != nil || step.LosesData {
			continue
		}
		on, ok := devices[step.On]
		if !ok {
			t.Fatalf("step %d: no connection is named %q", i, step.On)
		}
		on.take(t, i, step, names)
	}
	for _, device := range devices {
		device.expectNothing(t, len(exchange.Steps))
	}
}

func newDevice(name string, connection protocoltest.Connection) *device {
	made := 0
	options := Options{
		Client: connection.Client, Interactive: connection.Interactive,
		NewID: func() string { made++; return fmt.Sprintf("%s-%d", name, made) },
	}
	if connection.Transport == "tls" {
		options.Identity = &Identity{
			DeviceID: connection.DeviceID, KeyHash: connection.KeyHash,
			Sign: func(text []byte) (string, error) { return "signed " + string(text), nil },
		}
	}
	session := NewSession(options, nil)
	session.Connected()
	return &device{name: name, options: options, session: session, ids: map[string]int64{}}
}

func (d *device) take(t *testing.T, i int, step protocoltest.Step, names protocoltest.Names) {
	t.Helper()
	switch {
	case step.Client != nil:
		d.isHeld = false
		d.expect(t, i, step.Client, names)
	case step.Runner != nil:
		d.expectNothing(t, i)
		d.receive(t, i, names.Fill(t, step.Runner))
	case step.Types != nil:
		d.isHeld = true
		d.must(t, i, d.document(t, i, step.Types.DocumentID).Type(step.Types.Changes))
	case step.Saves != nil:
		d.isHeld = true
		var documents []*Document
		for _, id := range step.Saves.DocumentIDs {
			documents = append(documents, d.document(t, i, id))
		}
		d.session.Save(documents...)
	case step.Resolves != nil:
		d.isHeld = true
		resolves := step.Resolves
		d.must(t, i, d.document(t, i, resolves.DocumentID).Resolve(resolves.ConflictIDs, resolves.Changes))
	case step.Reverts != nil:
		d.isHeld = true
		d.must(t, i, d.document(t, i, step.Reverts.DocumentID).Revert())
	case step.Scrolls != nil:
		d.document(t, i, step.Scrolls.DocumentID).Want(step.Scrolls.Line)
	case step.Drops:
		d.session.Disconnected()
		d.ids = map[string]int64{}
	case step.Connects:
		d.session.Connected()
	case step.Relaunches:
		d.relaunch(t, i)
	case step.Shows != nil:
		d.shows(t, i, *step.Shows)
	default:
		t.Fatalf("step %d does nothing", i)
	}
}

func (d *device) relaunch(t *testing.T, i int) {
	t.Helper()
	body, err := MarshalKept(d.session.Kept())
	d.must(t, i, err)
	kept, err := UnmarshalKept(body)
	d.must(t, i, err)
	d.session = NewSession(d.options, kept)
	d.ids = map[string]int64{}
}

func (d *device) must(t *testing.T, i int, err error) {
	t.Helper()
	if err != nil {
		t.Fatalf("step %d, on %s: %v", i, d.name, err)
	}
}

func (d *device) document(t *testing.T, i int, id string) *Document {
	t.Helper()
	document, ok := d.session.Document(id)
	if !ok {
		t.Fatalf("step %d: %s hasn't opened %s", i, d.name, id)
	}
	return document
}

// What's typed is held until the next step from the client, so there can be something to send.
func (d *device) expectNothing(t *testing.T, i int) {
	t.Helper()
	if d.isHeld {
		return
	}
	message, ok, err := d.session.Next()
	d.must(t, i, err)
	if ok {
		t.Fatalf("step %d: %s sent %s %s, which the exchange doesn't have", i, d.name, message.Method, message.Params)
	}
}

func (d *device) expect(t *testing.T, i int, message json.RawMessage, names protocoltest.Names) {
	t.Helper()
	var want struct {
		ID     json.Number     `json:"id"`
		Method string          `json:"method"`
		Params json.RawMessage `json:"params"`
	}
	d.must(t, i, json.Unmarshal(message, &want))
	got, ok, err := d.session.Next()
	d.must(t, i, err)
	if !ok {
		d.ask(t, i, want.Method, names.Fill(t, want.Params))
		got, ok, err = d.session.Next()
		d.must(t, i, err)
	}
	if !ok {
		t.Fatalf("step %d: %s has nothing to send, not %s", i, d.name, want.Method)
	}
	if got.Method != want.Method {
		t.Fatalf("step %d: %s sent %s %s, not %s", i, d.name, got.Method, got.Params, want.Method)
	}
	if got.ID != nil {
		d.ids[want.ID.String()] = *got.ID
	}

	wantParams, gotParams := protocoltest.Value(t, want.Params), protocoltest.Value(t, got.Params)
	if want.Method == "document/edit" {
		document := d.document(t, i, wantParams.(map[string]any)["documentId"].(string))
		var edit protocol.EditDocument
		d.must(t, i, json.Unmarshal(got.Params, &edit))
		var fixed struct {
			Changes []protocol.Change `json:"changes"`
		}
		d.must(t, i, json.Unmarshal(want.Params, &fixed))
		// Two ways of writing the same edit are both right.
		if !rope.Equal(mustApply(document.shared.Text, edit.Changes), mustApply(document.shared.Text, fixed.Changes)) {
			t.Fatalf("step %d: %s sent the changes %v, not %v", i, d.name, edit.Changes, fixed.Changes)
		}
		delete(wantParams.(map[string]any), "changes")
		delete(gotParams.(map[string]any), "changes")
	}
	if want.Method == "cancel" {
		return
	}
	if !names.Match(wantParams, gotParams) {
		t.Fatalf("step %d: %s sent %s\n%s\nnot\n%s", i, d.name, got.Method, got.Params, want.Params)
	}
}

// Asks for what a session never asks for by itself.
func (d *device) ask(t *testing.T, i int, method string, params json.RawMessage) {
	t.Helper()
	switch method {
	case "document/open":
		var open protocol.OpenDocument
		d.must(t, i, json.Unmarshal(params, &open))
		d.session.OpenWithin(open.Path, open.Largest)
	case "document/close":
		var closed protocol.DocumentID
		d.must(t, i, json.Unmarshal(params, &closed))
		d.document(t, i, closed.DocumentID).Close()
	case "document/setEncoding":
		var encoding protocol.SetEncoding
		d.must(t, i, json.Unmarshal(params, &encoding))
		d.must(t, i, d.document(t, i, encoding.DocumentID).SetEncoding(encoding.Encoding, encoding.Reread))
	case "cancel":
		var cancel struct {
			ID json.Number `json:"id"`
		}
		d.must(t, i, json.Unmarshal(params, &cancel))
		d.must(t, i, d.session.Cancel(d.ids[cancel.ID.String()]))
	case "hello", "auth/signIn", "document/edit", "document/upload", "document/read":
		t.Fatalf("step %d: %s should have sent %s by itself", i, d.name, method)
	default:
		_, err := d.session.Request(method, params)
		d.must(t, i, err)
	}
}

func (d *device) receive(t *testing.T, i int, message json.RawMessage) {
	t.Helper()
	var numbered struct {
		ID *json.Number `json:"id"`
	}
	d.must(t, i, json.Unmarshal(message, &numbered))
	envelope, err := protocol.DecodeEnvelope(message)
	d.must(t, i, err)
	if numbered.ID != nil {
		id, ok := d.ids[numbered.ID.String()]
		if !ok {
			t.Fatalf("step %d: %s didn't send request %s", i, d.name, numbered.ID)
		}
		envelope.ID = &id
	}
	// A refused sign-in ends the conversation, which the exchange shows as the connection dropping.
	if err := d.session.Receive(envelope); err != nil && envelope.Error == nil {
		t.Fatalf("step %d, on %s: %v", i, d.name, err)
	}
}

func (d *device) shows(t *testing.T, i int, want protocoltest.Showing) {
	t.Helper()
	if want.Agreement != "" {
		if got := d.session.Agreement(); got != want.Agreement {
			t.Fatalf("step %d: %s says %s, not %s", i, d.name, got, want.Agreement)
		}
		return
	}
	document := d.document(t, i, want.DocumentID)
	if got := document.Text(); got != want.Text {
		t.Fatalf("step %d: %s shows %q, not %q", i, d.name, got, want.Text)
	}
	if got := document.State().Unsaved; got != want.Unsaved {
		t.Fatalf("step %d: on %s, unsaved is %t", i, d.name, got)
	}
	var others []string
	for _, conflict := range document.State().Conflicts {
		if conflict.Other.Text == nil {
			t.Fatalf("step %d: %s has a conflict with no other text", i, d.name)
		}
		others = append(others, *conflict.Other.Text)
	}
	if len(others) != len(want.Conflicts) || (len(others) > 0 && !reflect.DeepEqual(others, want.Conflicts)) {
		t.Fatalf("step %d: %s has the conflicts %q, not %q", i, d.name, others, want.Conflicts)
	}
}
