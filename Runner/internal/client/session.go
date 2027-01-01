// Package client speaks the Transom protocol to a runner. It never touches the network: whoever
// holds the connection sends what Next returns, and passes on what arrives with Receive.
package client

import (
	"encoding/json"
	"errors"
	"fmt"
	"slices"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// Identity is a paired device's ID, the runner's key it pinned, and its own key.
type Identity struct {
	DeviceID string
	KeyHash  string
	Sign     func(text []byte) (string, error)
}

// Options are what a session says of itself, and where it gets random IDs.
type Options struct {
	Client      protocol.ClientInfo
	Interactive bool
	// Identity is nil on the Unix socket. A device that's still pairing has no DeviceID yet.
	Identity *Identity
	NewID    func() string
}

type phase int

const (
	disconnected phase = iota
	connected
	greeting
	greeted
	signingIn
	ready
)

const savesAtMost = 1 + 3

type savingDocument struct {
	document *Document
	tries    int
}

// Session is a client's side of the conversation with one runner, across lost connections.
type Session struct {
	options   Options
	phase     phase
	nonce     string
	agreement protocol.Agreement
	nextID    int64
	answers   map[int64]func(protocol.Envelope) error
	asked     []protocol.Envelope
	documents []*Document
	saving    []savingDocument
	isSaving  bool
	received  []protocol.Envelope
}

// NewSession starts with no connection, and the documents kept from an earlier session.
func NewSession(options Options, kept []KeptDocument) *Session {
	session := &Session{options: options, answers: map[int64]func(protocol.Envelope) error{}}
	for _, document := range kept {
		session.documents = append(session.documents, restoredDocument(document, options.NewID))
	}
	return session
}

// Connected starts a new conversation on a new connection.
func (s *Session) Connected() {
	s.phase = connected
}

// Disconnected drops what was waiting for an answer, and keeps every document.
func (s *Session) Disconnected() {
	s.phase = disconnected
	s.nonce = ""
	s.answers = map[int64]func(protocol.Envelope) error{}
	s.asked = nil
	s.saving = nil
	s.isSaving = false
	for _, document := range s.documents {
		document.disconnected()
	}
	s.documents = slices.DeleteFunc(s.documents, func(d *Document) bool { return d.isClosed })
}

// Agreement says whether the runner and this client can work together, once it's known.
func (s *Session) Agreement() protocol.Agreement {
	return s.agreement
}

// Request asks for something the session doesn't ask for by itself. Its answer comes from Received.
func (s *Session) Request(method string, params any) (int64, error) {
	envelope, err := s.envelope(method, params)
	if err != nil {
		return 0, err
	}
	s.asked = append(s.asked, envelope)
	return *envelope.ID, nil
}

// Cancel stops a request that hasn't been answered.
func (s *Session) Cancel(id int64) error {
	params, err := json.Marshal(protocol.Cancel{ID: id})
	if err != nil {
		return fmt.Errorf("encoding cancel: %w", err)
	}
	s.asked = append(s.asked, protocol.Envelope{JSONRPC: "2.0", Method: "cancel", Params: params})
	return nil
}

// Open follows a file. One that's open already is given back, and one that turns out to be open
// under another path says so with SameAs. One the runner refused is tried again.
func (s *Session) Open(path string) *Document {
	return s.OpenWithin(path, 0)
}

// OpenWithin refuses a file with more bytes than largest, unless that's 0.
func (s *Session) OpenWithin(path string, largest int64) *Document {
	for _, document := range s.documents {
		if document.path == path && !document.isLeaving {
			document.closing = false
			if document.step == stepStopped {
				document.disconnected()
				document.largest = largest
			}
			return document
		}
	}
	document := newDocument(path, s.options.NewID)
	document.largest = largest
	s.documents = append(s.documents, document)
	return document
}

// Document finds an open document by its ID.
func (s *Session) Document(id string) (*Document, bool) {
	for _, document := range s.documents {
		if (document.followedID == id || document.shared.DocumentID == id) && !document.isLeaving {
			return document, true
		}
	}
	return nil, false
}

// Save saves documents once everything typed in them has been answered. One that can't be saved is
// left out, which its State or Refusal explains, and a lost connection forgets the rest.
func (s *Session) Save(documents ...*Document) {
	for _, document := range documents {
		s.saving = append(s.saving, savingDocument{document: document})
	}
}

// Kept is what has to be on this computer's disk for nothing typed to be lost, whenever the app is
// killed. It's written after every call that changes a document.
func (s *Session) Kept() []KeptDocument {
	var kept []KeptDocument
	for _, document := range s.documents {
		if document.hasUnanswered() {
			kept = append(kept, document.kept())
		}
	}
	return kept
}

// Received returns the messages since it was last called that the session leaves to its caller.
func (s *Session) Received() []protocol.Envelope {
	received := s.received
	s.received = nil
	return received
}

// Next returns the next message to send, if one is due.
func (s *Session) Next() (protocol.Envelope, bool, error) {
	switch s.phase {
	case disconnected, greeting, signingIn:
		return protocol.Envelope{}, false, nil
	case connected:
		s.phase = greeting
		return s.send("hello", protocol.Hello{
			Protocol: protocol.Current, Features: []string{},
			Client: s.options.Client, Interactive: s.options.Interactive,
		}, s.greeted)
	case greeted:
		if s.agreement != protocol.Compatible {
			return protocol.Envelope{}, false, nil
		}
		if identity := s.options.Identity; identity != nil && identity.DeviceID != "" {
			return s.signIn(identity)
		}
		return s.nextAsked()
	case ready:
	}
	if envelope, ok, err := s.nextAsked(); ok || err != nil {
		return envelope, ok, err
	}
	// A file being opened can turn out to be one that's closing, whose close would stop both.
	canClose := !slices.ContainsFunc(s.documents, func(d *Document) bool {
		return d.step == stepOpen || d.step == stepOpening
	})
	for _, document := range s.documents {
		method, params, answer := document.next(canClose)
		if method != "" {
			if method == "document/open" {
				answer = s.openedOnce(document, answer)
			}
			return s.send(method, params, answer)
		}
	}
	s.documents = slices.DeleteFunc(s.documents, func(d *Document) bool { return d.isClosed })
	return s.nextSave()
}

// Receive takes a message from the runner. An error means the conversation can't go on, and the
// connection should be closed.
func (s *Session) Receive(envelope protocol.Envelope) error {
	if envelope.ID != nil {
		answer, ok := s.answers[*envelope.ID]
		if !ok {
			return nil
		}
		delete(s.answers, *envelope.ID)
		if answer != nil {
			return answer(envelope)
		}
		s.received = append(s.received, envelope)
		return nil
	}
	if envelope.Method == "document/changed" {
		var changed protocol.DocumentChanged
		if err := json.Unmarshal(envelope.Params, &changed); err != nil {
			return fmt.Errorf("decoding document/changed: %w", err)
		}
		if document, ok := s.Document(changed.DocumentID); ok {
			return document.changed(changed)
		}
		return nil
	}
	s.received = append(s.received, envelope)
	return nil
}

func (s *Session) envelope(method string, params any) (protocol.Envelope, error) {
	body, err := json.Marshal(params)
	if err != nil {
		return protocol.Envelope{}, fmt.Errorf("encoding %s: %w", method, err)
	}
	s.nextID++
	id := s.nextID
	return protocol.Envelope{JSONRPC: "2.0", ID: &id, Method: method, Params: body}, nil
}

func (s *Session) send(
	method string, params any, answer func(protocol.Envelope) error,
) (protocol.Envelope, bool, error) {
	envelope, err := s.envelope(method, params)
	if err != nil {
		return protocol.Envelope{}, false, err
	}
	s.answers[*envelope.ID] = answer
	return envelope, true, nil
}

func (s *Session) nextAsked() (protocol.Envelope, bool, error) {
	if len(s.asked) == 0 {
		return protocol.Envelope{}, false, nil
	}
	envelope := s.asked[0]
	s.asked = s.asked[1:]
	if envelope.ID != nil {
		s.answers[*envelope.ID] = nil
		if envelope.Method == "pairing/pair" {
			s.answers[*envelope.ID] = s.paired
		}
	}
	return envelope, true, nil
}

func (s *Session) greeted(envelope protocol.Envelope) error {
	var result protocol.HelloResult
	if err := decodeAnswer(envelope, &result); err != nil {
		return err
	}
	s.agreement = protocol.Agree(protocol.Current, result.Protocol)
	s.nonce = result.Nonce
	s.phase = greeted
	if result.SignedIn && s.agreement == protocol.Compatible {
		s.phase = ready
	}
	return nil
}

func (s *Session) signIn(identity *Identity) (protocol.Envelope, bool, error) {
	signature, err := identity.Sign(protocol.SignInText(identity.KeyHash, identity.DeviceID, s.nonce))
	if err != nil {
		return protocol.Envelope{}, false, fmt.Errorf("signing in: %w", err)
	}
	s.phase = signingIn
	return s.send("auth/signIn", protocol.SignIn{DeviceID: identity.DeviceID, Signature: signature},
		func(envelope protocol.Envelope) error {
			var result protocol.SignInResult
			if err := decodeAnswer(envelope, &result); err != nil {
				return err
			}
			s.phase = ready
			return nil
		})
}

func (s *Session) paired(envelope protocol.Envelope) error {
	s.received = append(s.received, envelope)
	if envelope.IsRefused() || s.options.Identity == nil {
		return nil
	}
	var result protocol.PairResult
	if err := decodeAnswer(envelope, &result); err != nil {
		return err
	}
	s.options.Identity.DeviceID = result.DeviceID
	return nil
}

// Leaves one document for each file, since the runner sends this connection only one set of changes.
func (s *Session) openedOnce(document *Document, answer answer) answer {
	return func(envelope protocol.Envelope) error {
		if err := answer(envelope); err != nil || document.hasUnanswered() || document.step != stepFollow {
			return err
		}
		for _, other := range s.documents {
			if other == document || other.isLeaving || other.followedID != document.followedID {
				continue
			}
			other.closing = false
			document.sameAs = other
			document.isClosed = true
			s.documents = slices.DeleteFunc(s.documents, func(d *Document) bool { return d == document })
			for i := range s.saving {
				if s.saving[i].document == document {
					s.saving[i].document = other
				}
			}
			return nil
		}
		return nil
	}
}

// Every document being saved goes in one request, once all of them are ready for it.
func (s *Session) nextSave() (protocol.Envelope, bool, error) {
	if s.isSaving {
		return protocol.Envelope{}, false, nil
	}
	// A conflict has to be settled first, which the document's state already shows.
	s.saving = slices.DeleteFunc(s.saving, func(saving savingDocument) bool {
		document := saving.document
		return document.isClosed || document.step == stepStopped ||
			len(document.shared.State.Conflicts) > 0 || saving.tries == savesAtMost
	})
	if len(s.saving) == 0 || slices.ContainsFunc(s.saving, func(saving savingDocument) bool {
		return !saving.document.isSettled()
	}) {
		return protocol.Envelope{}, false, nil
	}
	var params protocol.SaveDocuments
	for i := range s.saving {
		s.saving[i].tries++
		shared := s.saving[i].document.shared
		params.Documents = append(params.Documents, protocol.DocumentToSave{DocumentVersion: protocol.DocumentVersion{
			DocumentID: shared.DocumentID, Version: shared.Version,
		}})
	}
	s.isSaving = true
	sent := len(s.saving)
	return s.send("documents/save", params, func(envelope protocol.Envelope) error {
		s.isSaving = false
		return s.saved(envelope, sent)
	})
}

func (s *Session) saved(envelope protocol.Envelope, sent int) error {
	answered := s.saving[:sent]
	s.saving = slices.Clone(s.saving[sent:])
	if envelope.IsRefused() {
		s.received = append(s.received, envelope)
		return nil
	}
	var result protocol.SaveDocumentsResult
	if err := decodeAnswer(envelope, &result); err != nil {
		return err
	}
	if len(result.Documents) != sent {
		return fmt.Errorf("%d documents were saved, and %d answered", sent, len(result.Documents))
	}
	refused := false
	for i, saved := range result.Documents {
		switch {
		case saved.State != nil:
			answered[i].document.takeState(*saved.State)
		case saved.Error != nil && saved.Error.Code == protocol.CodeOutOfDate:
			s.saving = append(s.saving, answered[i])
		default:
			refused = true
		}
	}
	if refused {
		s.received = append(s.received, envelope)
	}
	return nil
}

// encoding/json leaves zeros for what an answer lacks, and version 0 of an empty state would put a
// document's text out of step with the runner's.
func checkAnswer(version protocol.Version, state protocol.DocumentState) error {
	if version <= 0 || state.Path == "" {
		return errors.New("an answer about a document has no version or state")
	}
	return nil
}

func decodeAnswer(envelope protocol.Envelope, result any) error {
	if envelope.IsRefused() {
		return envelope.Error
	}
	if err := json.Unmarshal(envelope.Result, result); err != nil {
		return fmt.Errorf("decoding an answer: %w", err)
	}
	return nil
}
