package protocol_test

import (
	"bytes"
	"encoding/json"
	"os"
	"reflect"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/protocoltest"
	"github.com/tjdraper/transom/Runner/internal/rope"
)

// One connection, as the spec's rules see it.
type conversation struct {
	protocoltest.Connection
	hasStarted bool
	signedIn   bool
	isClosing  bool
	waiting    map[int64]asked
}

type asked struct {
	message   protocol.Message
	params    any
	mustFail  protocol.Code
	malformed bool
}

type checker struct {
	conversations map[string]*conversation
	names         protocoltest.Names
	texts         texts
}

func TestExchangesFollowTheSpec(t *testing.T) {
	for name, exchange := range protocoltest.Exchanges(t) {
		t.Run(name, func(t *testing.T) {
			if exchange.Description == "" || len(exchange.Steps) == 0 {
				t.Fatal("an exchange needs a description and steps")
			}
			check := checker{conversations: map[string]*conversation{}, names: protocoltest.Names{}, texts: texts{}}
			for name, connection := range exchange.Connections {
				check.conversations[name] = &conversation{Connection: connection}
				check.conversations[name].start()
			}
			for i, step := range exchange.Steps {
				check.step(t, i, step)
			}
			for name, conversation := range check.conversations {
				for id, request := range conversation.waiting {
					t.Errorf("%s: request %d, %s, has no answer", name, id, request.message.Method)
				}
			}
		})
	}
}

func (c *conversation) start() {
	c.hasStarted, c.isClosing = false, false
	c.signedIn = c.Transport == "local"
	c.waiting = map[int64]asked{}
}

func (c *checker) step(t *testing.T, i int, step protocoltest.Step) {
	t.Helper()
	conversation := c.conversations[step.On]
	switch {
	case step.Disk != nil || step.LosesData:
	case conversation == nil:
		t.Fatalf("step %d: no connection is named %q", i, step.On)
	case step.Client != nil:
		envelope := c.envelope(t, i, conversation, step.Client)
		c.fromClient(t, i, conversation, envelope, step.Malformed)
	case step.Runner != nil:
		envelope := c.envelope(t, i, conversation, step.Runner)
		c.fromRunner(t, i, conversation, envelope)
	case step.Drops || step.Relaunches:
		conversation.start()
	}
}

func (c *checker) envelope(t *testing.T, i int, on *conversation, message json.RawMessage) protocol.Envelope {
	t.Helper()
	if on.isClosing {
		t.Fatalf("step %d: a message after connection/closing", i)
	}
	filled := c.names.Fill(t, message)
	limit := protocol.MaxMessageSize
	if !on.signedIn {
		limit = protocol.MaxUnauthenticatedMessageSize
	}
	var wire bytes.Buffer
	if err := protocol.WriteMessage(&wire, filled); err != nil {
		t.Fatalf("step %d: %v", i, err)
	}
	body, err := protocol.ReadMessage(&wire, limit)
	if err != nil || !bytes.Equal(body, filled) {
		t.Fatalf("step %d: the message changed on the way: %v", i, err)
	}
	envelope, err := protocol.DecodeEnvelope(body)
	if err != nil {
		t.Fatalf("step %d: %v", i, err)
	}
	return envelope
}

func (c *checker) fromClient(t *testing.T, i int, on *conversation, envelope protocol.Envelope, malformed bool) {
	t.Helper()
	if envelope.Result != nil || envelope.Error != nil {
		t.Fatalf("step %d: a client sends no answers", i)
	}
	if malformed {
		on.waiting[*envelope.ID] = asked{malformed: true}
		return
	}
	message, ok := protocol.LookUp(envelope.Method)
	if !ok || !message.FromClient || message.Notification != (envelope.ID == nil) {
		t.Fatalf("step %d: a client doesn't send %s like this", i, envelope.Method)
	}
	if !on.hasStarted && envelope.Method != "hello" && envelope.Method != "health" {
		t.Fatalf("step %d: a connection doesn't start with %s", i, envelope.Method)
	}
	on.hasStarted = true
	params := message.NewParams()
	decode(t, i, envelope.Method, envelope.Params, params)
	if message.Notification {
		return
	}
	if _, ok := on.waiting[*envelope.ID]; ok {
		t.Fatalf("step %d: request ID %d is already in use", i, *envelope.ID)
	}
	request := asked{message: message, params: params}
	switch {
	case !on.signedIn && !message.BeforeSignIn:
		request.mustFail = protocol.CodeUnauthenticated
	case message.LocalOnly && on.Transport != "local":
		request.mustFail = protocol.CodeLocalOnly
	case message.NeedsPerson && (!on.Interactive || !byPerson(params)):
		request.mustFail = protocol.CodeNeedsPerson
	}
	on.waiting[*envelope.ID] = request
}

func byPerson(params any) bool {
	return reflect.ValueOf(params).Elem().FieldByName("ByPerson").Bool()
}

func (c *checker) fromRunner(t *testing.T, i int, on *conversation, envelope protocol.Envelope) {
	t.Helper()
	if envelope.ID == nil {
		message, ok := protocol.LookUp(envelope.Method)
		if !ok || message.FromClient {
			t.Fatalf("step %d: the runner doesn't send %q", i, envelope.Method)
		}
		if !on.signedIn {
			t.Fatalf("step %d: a notification before signing in", i)
		}
		params := message.NewParams()
		decode(t, i, envelope.Method, envelope.Params, params)
		if changed, ok := params.(*protocol.DocumentChanged); ok {
			c.texts.changed(t, i, *changed)
		}
		on.isClosing = envelope.Method == "connection/closing"
		return
	}

	request, ok := on.waiting[*envelope.ID]
	if !ok || envelope.Method != "" || (envelope.Result == nil) == (envelope.Error == nil) {
		t.Fatalf("step %d: this doesn't answer a request", i)
	}
	delete(on.waiting, *envelope.ID)
	if envelope.Error != nil {
		if request.mustFail != 0 && envelope.Error.Code != request.mustFail {
			t.Fatalf("step %d: %s should be refused with %d", i, request.message.Method, request.mustFail)
		}
		if envelope.Error.Message == "" {
			t.Fatalf("step %d: an error with no message", i)
		}
		return
	}
	if request.mustFail != 0 || request.malformed {
		t.Fatalf("step %d: %s should be refused", i, request.message.Method)
	}
	result := request.message.NewResult()
	decode(t, i, request.message.Method, envelope.Result, result)
	switch result := result.(type) {
	case *protocol.HelloResult:
		if result.SignedIn != on.signedIn || (result.Runner != nil) != on.signedIn || (result.Nonce == "") != on.signedIn {
			t.Fatalf("step %d: only a signed-in connection is told of the runner, and any other gets a nonce", i)
		}
	case *protocol.SignInResult:
		on.signedIn = true
	default:
		c.texts.answered(t, i, request.params, result)
	}
}

// Decodes with no field unknown, and none of the message's own left out.
func decode(t *testing.T, i int, method string, body json.RawMessage, value any) {
	t.Helper()
	if err := protocoltest.DecodeStrictly(body, value); err != nil {
		t.Fatalf("step %d: %s: %v", i, method, err)
	}
	encoded, err := json.Marshal(value)
	if err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(protocoltest.Value(t, encoded), protocoltest.Value(t, body)) {
		t.Fatalf("step %d: %s is\n%s\nand its type says\n%s", i, method, body, encoded)
	}
}

// Every version's text in an exchange, so its changes can be checked against each other.
type texts map[protocol.DocumentVersion]string

func (x texts) learn(t *testing.T, i int, id string, version protocol.Version, text string) {
	t.Helper()
	key := protocol.DocumentVersion{DocumentID: id, Version: version}
	if known, ok := x[key]; ok && known != text {
		t.Fatalf("step %d: version %d of %s is %q, and was %q", i, version, id, text, known)
	}
	x[key] = text
}

func (x texts) follow(
	t *testing.T, i int, id string, from, version protocol.Version, changes []protocol.Change, state *protocol.DocumentState,
) {
	t.Helper()
	text, ok := x[protocol.DocumentVersion{DocumentID: id, Version: from}]
	if ok && (changes != nil || from == version) {
		changed, err := protocol.Apply(rope.New(text), changes)
		if err != nil {
			t.Fatalf("step %d: %v", i, err)
		}
		x.learn(t, i, id, version, changed.String())
	}
	text, ok = x[protocol.DocumentVersion{DocumentID: id, Version: version}]
	if !ok || state == nil {
		return
	}
	for _, conflict := range state.Conflicts {
		if conflict.End > protocol.ByteOffset(len(text)) || conflict.Start > conflict.End ||
			(conflict.Start > 0 && text[conflict.Start-1] != '\n') ||
			(conflict.End < protocol.ByteOffset(len(text)) && conflict.End > 0 && text[conflict.End-1] != '\n') {
			t.Fatalf("step %d: %s doesn't cover whole lines of %q", i, conflict.ConflictID, text)
		}
	}
}

func (x texts) changed(t *testing.T, i int, changed protocol.DocumentChanged) {
	t.Helper()
	x.follow(t, i, changed.DocumentID, changed.From, changed.Version, changed.Changes, &changed.State)
}

func (x texts) edited(t *testing.T, i int, id string, version protocol.Version, merged *protocol.Merged, state *protocol.DocumentState) {
	t.Helper()
	if merged == nil {
		x.follow(t, i, id, version, version, nil, state)
		return
	}
	x.follow(t, i, id, version, merged.Version, merged.Changes, state)
}

func (x texts) answered(t *testing.T, i int, params, result any) {
	t.Helper()
	switch params := params.(type) {
	case *protocol.OpenDocument:
		opened := result.(*protocol.OpenDocumentResult)
		if opened.From != nil {
			x.follow(t, i, opened.DocumentID, *opened.From, opened.Version, *opened.Changes, &opened.State)
		} else if text := opened.Text.Text; text != nil && int64(len(*text)) == opened.Size {
			x.learn(t, i, opened.DocumentID, opened.Version, *text)
			if opened.Lines != int64(strings.Count(*text, "\n"))+1 {
				t.Fatalf("step %d: %q doesn't have %d lines", i, *text, opened.Lines)
			}
		}
	case *protocol.EditDocument:
		edited := result.(*protocol.EditDocumentResult)
		x.follow(t, i, params.DocumentID, params.Version, edited.Version, params.Changes, nil)
		x.edited(t, i, params.DocumentID, edited.Version, edited.Merged, &edited.State)
	case *protocol.UploadDocument:
		uploaded := result.(*protocol.UploadDocumentResult)
		if uploaded.State != nil && params.UploadID == "" {
			x.learn(t, i, params.DocumentID, uploaded.Version, params.Text)
			x.edited(t, i, params.DocumentID, uploaded.Version, uploaded.Merged, uploaded.State)
		}
	case *protocol.ResolveConflicts:
		resolved := result.(*protocol.EditDocumentResult)
		x.edited(t, i, params.DocumentID, resolved.Version, resolved.Merged, &resolved.State)
	case *protocol.DocumentVersion:
		reverted := result.(*protocol.EditDocumentResult)
		x.edited(t, i, params.DocumentID, reverted.Version, reverted.Merged, &reverted.State)
	}
}

func TestMessagesMatchTheSpec(t *testing.T) {
	section := specSection(t, "## 18. Messages", "## 19.")
	row := regexp.MustCompile("(?m)^\\| (`.+`) \\| ?(.*?) ?\\|$")
	var want []string
	for _, match := range row.FindAllStringSubmatch(section, -1) {
		for _, method := range regexp.MustCompile("`([^`]+)`").FindAllStringSubmatch(match[1], -1) {
			want = append(want, method[1]+" "+match[2])
		}
	}
	var got []string
	for _, message := range protocol.Messages {
		var notes []string
		for _, note := range []struct {
			applies bool
			text    string
		}{
			{message.BeforeSignIn, "B"},
			{message.LocalOnly, "L"},
			{message.NeedsPerson, "P"},
			{message.Notification && message.FromClient, "Client"},
			{message.Notification && !message.FromClient, "Runner"},
		} {
			if note.applies {
				notes = append(notes, note.text)
			}
		}
		got = append(got, message.Method+" "+strings.Join(notes, ", "))
	}
	slices.Sort(want)
	slices.Sort(got)
	if !slices.Equal(got, want) {
		t.Errorf("the messages are\n%s\nand the spec has\n%s", strings.Join(got, "\n"), strings.Join(want, "\n"))
	}
}

func TestEverythingIsInAnExchange(t *testing.T) {
	section := specSection(t, "## 16. Errors", "## 17.")
	missing := map[string]bool{}
	for _, match := range regexp.MustCompile("(?m)^\\| (-?\\d+) \\| `(\\w+)`").FindAllStringSubmatch(section, -1) {
		number, err := strconv.Atoi(match[1])
		if err != nil {
			t.Fatal(err)
		}
		if name := protocol.Code(number).String(); name != match[2] {
			t.Errorf("error %d is %q, and the spec has %q", number, name, match[2])
		}
		missing[match[2]] = true
	}
	for _, message := range protocol.Messages {
		missing[message.Method] = true
	}
	for _, exchange := range protocoltest.Exchanges(t) {
		for _, step := range exchange.Steps {
			for _, message := range []json.RawMessage{step.Client, step.Runner} {
				if message != nil {
					forgetFound(protocoltest.Value(t, message), missing)
				}
			}
		}
	}
	for name := range missing {
		t.Errorf("no exchange has %s", name)
	}
}

func forgetFound(value any, missing map[string]bool) {
	switch value := value.(type) {
	case map[string]any:
		if method, ok := value["method"].(string); ok {
			delete(missing, method)
		}
		if code, ok := value["code"].(json.Number); ok {
			if number, err := strconv.Atoi(code.String()); err == nil {
				delete(missing, protocol.Code(number).String())
			}
		}
		for _, inner := range value {
			forgetFound(inner, missing)
		}
	case []any:
		for _, inner := range value {
			forgetFound(inner, missing)
		}
	}
}

func specSection(t *testing.T, from, to string) string {
	t.Helper()
	body, err := os.ReadFile("../../../Protocol/spec.md")
	if err != nil {
		t.Fatal(err)
	}
	_, section, ok := strings.Cut(string(body), from)
	if !ok {
		t.Fatalf("the spec has no %q", from)
	}
	section, _, _ = strings.Cut(section, to)
	return section
}
