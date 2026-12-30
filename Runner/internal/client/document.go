package client

import (
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/rope"
)

const pieceSize = 1 << 20

// ErrNotReady is returned for a change to a document whose text hasn't all arrived, or for a choice
// made while something typed is still unanswered.
var ErrNotReady = errors.New("the document isn't ready")

// Shared is a text that the client and the runner both have.
type Shared struct {
	DocumentID string                 `json:"documentId"`
	Version    protocol.Version       `json:"version"`
	Text       rope.Rope              `json:"text"`
	State      protocol.DocumentState `json:"state"`
}

// WaitingEdit is an edit that was sent, and hasn't been answered.
type WaitingEdit struct {
	EditID  string            `json:"editId"`
	Changes []protocol.Change `json:"changes"`
}

// KeptDocument is a document with something typed that the runner hasn't answered.
type KeptDocument struct {
	Path    string            `json:"path"`
	Shared  Shared            `json:"shared"`
	Waiting *WaitingEdit      `json:"waiting"`
	Typed   []protocol.Change `json:"typed"`
}

type step int

const (
	stepOpen step = iota
	stepOpening
	stepUpload
	stepFollow
	// The runner refused an edit for a reason that sending it again wouldn't change.
	stepStopped
)

type upload struct {
	documentID string
	uploadID   string
	offset     int64
	keep       bool
	isAsked    bool
}

// A choice a person made looking at the current text.
type choice struct {
	method string
	params any
}

// Document is an open file, with what was typed in it on top of the text shared with the runner.
type Document struct {
	path  string
	newID func() string
	step  step
	// followedID is the document's ID on this connection. The shared text keeps its own ID until the
	// text that replaces it has all arrived, so an edit never names a version of the wrong one.
	followedID string
	shared     Shared
	// others has each conflict's other text, since the runner sends it only once.
	others  map[string]protocol.SentText
	waiting *WaitingEdit
	isSent  bool
	// typed is made to the text that waiting makes.
	typed []protocol.Change
	text  rope.Rope
	// isLoaded is false until the first text has all arrived.
	isLoaded bool
	// isBehind is true once a change was ignored that no answer is about to bring.
	isBehind bool
	reading  *arriving
	unread   []*arriving
	upload   *upload
	choice   *choice
	refusal  *protocol.Error
	closing  bool
	// isLeaving is true once the runner has been asked to stop sending changes.
	isLeaving bool
	isClosed  bool
	sameAs    *Document
	// largest is the most bytes to open without asking the person, or 0.
	largest int64
}

func newDocument(path string, newID func() string) *Document {
	return &Document{path: path, newID: newID, others: map[string]protocol.SentText{}}
}

func restoredDocument(kept KeptDocument, newID func() string) *Document {
	document := newDocument(kept.Path, newID)
	document.shared = kept.Shared
	document.followedID = kept.Shared.DocumentID
	document.waiting = kept.Waiting
	document.typed = kept.Typed
	document.isLoaded = true
	document.text = kept.Shared.Text
	if kept.Waiting != nil {
		document.text = mustApply(document.text, kept.Waiting.Changes)
	}
	document.text = mustApply(document.text, kept.Typed)
	return document
}

func (k KeptDocument) check() error {
	text := k.Shared.Text
	if k.Waiting != nil {
		var err error
		if text, err = protocol.Apply(text, k.Waiting.Changes); err != nil {
			return fmt.Errorf("the waiting edit: %w", err)
		}
	}
	if _, err := protocol.Apply(text, k.Typed); err != nil {
		return fmt.Errorf("what was typed: %w", err)
	}
	return nil
}

// Text is what to show: the shared text with everything typed since.
func (d *Document) Text() string {
	return d.text.String()
}

// State is everything else, with every conflict's other text that has arrived.
func (d *Document) State() protocol.DocumentState {
	return d.shared.State
}

// Refusal is why the runner refused an edit, if it did. What was typed is still kept.
func (d *Document) Refusal() *protocol.Error {
	return d.refusal
}

// SameAs is the document that was already open for the same file, under another path. It takes this
// one's place.
func (d *Document) SameAs() *Document {
	return d.sameAs
}

// Type changes the text. It never waits, and what it changed is sent by the session's Next.
func (d *Document) Type(changes []protocol.Change) error {
	if !d.isLoaded {
		return ErrNotReady
	}
	text, err := protocol.Apply(d.text, changes)
	if err != nil {
		return fmt.Errorf("typing: %w", err)
	}
	d.text = text
	d.typed = protocol.Compose(d.typed, changes)
	if d.reading != nil {
		d.reading = nil
		d.isBehind = true
	}
	return nil
}

// Resolve settles conflicts, making changes to the text as part of it.
func (d *Document) Resolve(conflictIDs []string, changes []protocol.Change) error {
	return d.choose("document/resolve", protocol.ResolveConflicts{
		DocumentID: d.shared.DocumentID, Version: d.shared.Version, ConflictIDs: conflictIDs, Changes: append([]protocol.Change{}, changes...),
	})
}

// Revert throws away the unsaved edits.
func (d *Document) Revert() error {
	return d.choose("document/revert", protocol.DocumentVersion{
		DocumentID: d.shared.DocumentID, Version: d.shared.Version,
	})
}

// SetEncoding changes the encoding the file is saved in, or reads it again as that one.
func (d *Document) SetEncoding(encoding string, reread bool) error {
	return d.choose("document/setEncoding", protocol.SetEncoding{
		DocumentID: d.shared.DocumentID, Version: d.shared.Version, Encoding: encoding, Reread: reread,
	})
}

// Close stops following the file, once everything typed in it has been answered.
func (d *Document) Close() {
	d.closing = true
}

func (d *Document) choose(method string, params any) error {
	if !d.isSettled() || d.choice != nil {
		return ErrNotReady
	}
	d.refusal = nil
	d.choice = &choice{method: method, params: params}
	return nil
}

// Want says that someone is looking at a line. If it hasn't arrived, it's asked for next.
func (d *Document) Want(line int64) {
	if d.reading != nil {
		d.reading.wanted = line
	}
}

func (d *Document) hasUnanswered() bool {
	return (d.waiting != nil && len(d.waiting.Changes) > 0) || len(d.typed) > 0
}

// Whether the text on screen is the newest the client has been told of.
func (d *Document) isSettled() bool {
	return d.step == stepFollow && d.isLoaded && d.waiting == nil && len(d.typed) == 0 && !d.isBehind && d.reading == nil
}

func (d *Document) kept() KeptDocument {
	return KeptDocument{Path: d.path, Shared: d.shared, Waiting: d.waiting, Typed: d.typed}
}

func (d *Document) disconnected() {
	d.step = stepOpen
	d.isClosed = d.isClosed || ((d.closing || d.isLeaving) && !d.hasUnanswered())
	d.isLeaving = false
	d.isSent = false
	d.isBehind = false
	d.reading = nil
	d.unread = nil
	d.upload = nil
	d.choice = nil
	d.refusal = nil
	if d.waiting != nil && len(d.waiting.Changes) == 0 {
		d.waiting = nil
	}
}

type answer = func(protocol.Envelope) error

// The next request for this document, or no method when none is due.
func (d *Document) next(canClose bool) (string, any, answer) {
	switch d.step {
	case stepOpen:
		return d.nextOpen()
	case stepUpload:
		return d.nextUpload()
	case stepFollow:
	case stepStopped:
		d.isClosed = d.closing && !d.hasUnanswered()
		return "", nil, nil
	case stepOpening:
		return "", nil, nil
	}
	isLeft := d.closing && canClose && !d.hasUnanswered()
	if d.reading != nil && !isLeft {
		if piece := d.reading.next(); piece != nil {
			return d.nextPiece(d.reading, piece)
		}
	}
	if len(d.unread) > 0 && !isLeft {
		if piece := d.unread[0].next(); piece != nil {
			return d.nextPiece(d.unread[0], piece)
		}
	}
	if d.waiting == nil && d.isLoaded && d.reading == nil && (len(d.typed) > 0 || d.isBehind) {
		first, rest := splitChanges(d.typed, editWeightLimit)
		d.waiting = &WaitingEdit{EditID: d.newID(), Changes: append([]protocol.Change{}, first...)}
		d.typed = rest
	}
	if d.waiting != nil && !d.isSent {
		d.isSent = true
		return "document/edit", protocol.EditDocument{
			DocumentID: d.shared.DocumentID, Version: d.shared.Version, EditID: d.waiting.EditID, Changes: d.waiting.Changes,
		}, d.edited
	}
	if d.choice != nil {
		chosen := d.choice
		d.choice = nil
		return chosen.method, chosen.params, d.chosen
	}
	if isLeft {
		d.closing = false
		d.isLeaving = true
		return "document/close", protocol.DocumentID{DocumentID: d.followedID}, func(protocol.Envelope) error {
			d.isClosed = true
			return nil
		}
	}
	return "", nil, nil
}

func (d *Document) nextOpen() (string, any, answer) {
	d.step = stepOpening
	params := protocol.OpenDocument{Path: d.path, Largest: d.largest}
	if d.isLoaded {
		params.Largest = 0
		hash := d.shared.Text.Hash()
		params.Have = &protocol.Have{
			DocumentID: d.shared.DocumentID, Version: d.shared.Version,
			Hash: base64.StdEncoding.EncodeToString(hash[:]),
		}
	}
	return "document/open", params, d.opened
}

func (d *Document) opened(envelope protocol.Envelope) error {
	if envelope.IsRefused() {
		d.refuse(envelope.Error)
		return nil
	}
	var result protocol.OpenDocumentResult
	if err := decodeAnswer(envelope, &result); err != nil {
		return err
	}
	if err := checkAnswer(result.Version, result.State); err != nil {
		return err
	}
	d.followedID = result.DocumentID
	if !d.isLoaded {
		d.step = stepFollow
		d.startReading(result)
		d.takeState(result.State)
		return nil
	}

	hadUnsaved := d.shared.State.Unsaved || len(d.shared.State.Conflicts) > 0
	isNew := result.DocumentID != d.shared.DocumentID
	isGone := result.Text.Sent && result.Text.Text == nil
	needsBase := result.From == nil && d.hasUnanswered()
	if isGone || (isNew && hadUnsaved) || needsBase {
		d.step = stepUpload
		d.upload = &upload{documentID: result.DocumentID, keep: isGone || (isNew && hadUnsaved)}
		d.remember(result.State.Conflicts)
		return nil
	}

	d.step = stepFollow
	d.takeState(result.State)
	if result.From == nil {
		d.startReading(result)
		return nil
	}
	d.shared.DocumentID = result.DocumentID
	d.shared.Version = *result.From
	return d.take(&protocol.Merged{Version: result.Version, Changes: *result.Changes})
}

func (d *Document) nextUpload() (string, any, answer) {
	if d.upload.isAsked {
		return "", nil, nil
	}
	d.upload.isAsked = true
	end := pieceEnd(d.shared.Text, d.upload.offset)
	params := protocol.UploadDocument{
		DocumentID: d.upload.documentID, UploadID: d.upload.uploadID, Text: d.shared.Text.Slice(d.upload.offset, end).String(),
	}
	d.upload.offset = end
	if end == d.shared.Text.Size() {
		params.Done = true
		if d.upload.keep {
			params.Keep = true
			params.Unsaved = d.shared.State.Unsaved
			params.Conflicts = d.shared.State.Conflicts
		}
	}
	return "document/upload", params, d.uploaded
}

func (d *Document) uploaded(envelope protocol.Envelope) error {
	if envelope.IsRefused() {
		d.refuse(envelope.Error)
		return nil
	}
	var result protocol.UploadDocumentResult
	if err := decodeAnswer(envelope, &result); err != nil {
		return err
	}
	if result.State == nil {
		d.upload.uploadID = result.UploadID
		d.upload.isAsked = false
		return nil
	}
	if err := checkAnswer(result.Version, *result.State); err != nil {
		return err
	}
	d.shared.DocumentID = d.upload.documentID
	d.shared.Version = result.Version
	d.upload = nil
	d.step = stepFollow
	d.takeState(*result.State)
	return d.take(result.Merged)
}

func (d *Document) edited(envelope protocol.Envelope) error {
	if envelope.IsRefused() {
		d.refuse(envelope.Error)
		return nil
	}
	var result protocol.EditDocumentResult
	if err := decodeAnswer(envelope, &result); err != nil {
		return err
	}
	if err := checkAnswer(result.Version, result.State); err != nil {
		return err
	}
	d.shared.Text = mustApply(d.shared.Text, d.waiting.Changes)
	d.shared.Version = result.Version
	d.waiting = nil
	d.isSent = false
	d.takeState(result.State)
	return d.take(result.Merged)
}

func (d *Document) chosen(envelope protocol.Envelope) error {
	if envelope.IsRefused() {
		d.refusal = envelope.Error
		return nil
	}
	var result protocol.EditDocumentResult
	if err := decodeAnswer(envelope, &result); err != nil {
		return err
	}
	if err := checkAnswer(result.Version, result.State); err != nil {
		return err
	}
	d.takeState(result.State)
	return d.take(result.Merged)
}

func (d *Document) changed(changed protocol.DocumentChanged) error {
	if d.step != stepFollow {
		// A conflict's other text is sent only once.
		d.remember(changed.State.Conflicts)
		return nil
	}
	d.takeState(changed.State)
	if changed.From == changed.Version {
		return nil
	}
	if changed.From != d.shared.Version {
		// An unanswered edit's answer brings this. With none, the client has to ask.
		d.isBehind = d.isBehind || d.waiting == nil
		return nil
	}
	return d.take(&protocol.Merged{Version: changed.Version, Changes: changed.Changes})
}

// Makes changes from elsewhere, or ignores them when there's something typed on top.
func (d *Document) take(merged *protocol.Merged) error {
	if merged == nil {
		d.isBehind = false
		return nil
	}
	if d.waiting != nil {
		return nil
	}
	if len(d.typed) > 0 || d.reading != nil {
		d.isBehind = true
		return nil
	}
	d.isBehind = false
	if merged.Changes == nil && merged.Version != d.shared.Version {
		d.reading = newArriving(merged.Version, "")
		return nil
	}
	text, err := protocol.Apply(d.shared.Text, merged.Changes)
	if err != nil {
		return fmt.Errorf("taking a change: %w", err)
	}
	d.shared.Text = text
	d.shared.Version = merged.Version
	d.text = text
	return nil
}

func (d *Document) startReading(result protocol.OpenDocumentResult) {
	d.reading = newArriving(result.Version, "")
	d.reading.size = result.Size
	if result.Text.Text != nil {
		d.reading.add(0, 0, true, rope.New(*result.Text.Text))
	}
	if !d.isLoaded {
		d.text = d.reading.beginning()
	}
	d.finishReading()
}

func (d *Document) finishReading() {
	if !d.reading.isWhole() {
		return
	}
	d.shared.DocumentID = d.followedID
	d.shared.Text = d.reading.beginning()
	d.shared.Version = d.reading.version
	d.text = d.shared.Text
	d.reading = nil
	d.isLoaded = true
}

func (d *Document) nextPiece(text *arriving, asked *piece) (string, any, answer) {
	params := protocol.ReadDocument{
		DocumentID: d.followedID, Version: text.version, ConflictID: text.conflictID, Line: asked.line, Length: pieceSize,
	}
	if asked.line == nil {
		start := protocol.ByteOffset(asked.start)
		params.Offset, params.Length = &start, asked.end-asked.start
	}
	return "document/read", params, func(envelope protocol.Envelope) error {
		isReading := d.reading == text
		if !isReading && (len(d.unread) == 0 || d.unread[0] != text) {
			// Something was typed since, or another piece was refused.
			return nil
		}
		if envelope.IsRefused() {
			d.pieceRefused(text, envelope.Error)
			return nil
		}
		var result protocol.ReadDocumentResult
		if err := decodeAnswer(envelope, &result); err != nil {
			return err
		}
		if err := text.take(asked, result); err != nil {
			return err
		}
		if isReading {
			if !d.isLoaded {
				d.text = text.beginning()
			}
			d.finishReading()
		} else if text.isWhole() {
			d.unread = d.unread[1:]
			d.others[text.conflictID] = protocol.Text(text.beginning().String())
			d.fillConflicts()
		}
		return nil
	}
}

func (d *Document) pieceRefused(piece *arriving, refusal *protocol.Error) {
	if d.reading == piece {
		d.reading = nil
		d.refuse(refusal)
		return
	}
	if len(d.unread) > 0 && d.unread[0] == piece {
		d.unread = d.unread[1:]
	}
}

// Nothing typed is ever dropped for an error. Opening the document again sorts out a version or a
// document the runner no longer has.
func (d *Document) refuse(refusal *protocol.Error) {
	d.isSent = false
	if d.step == stepFollow && (refusal.Code == protocol.CodeVersionGone || refusal.Code == protocol.CodeNotFound) {
		d.disconnected()
		return
	}
	d.step = stepStopped
	d.refusal = refusal
}

func (d *Document) takeState(state protocol.DocumentState) {
	d.remember(state.Conflicts)
	d.shared.State = state
	d.path = state.Path
	d.fillConflicts()
}

func (d *Document) remember(conflicts []protocol.Conflict) {
	for _, conflict := range conflicts {
		if !conflict.Other.Sent {
			continue
		}
		d.others[conflict.ConflictID] = conflict.Other
		if conflict.Other.Text == nil {
			d.unread = append(d.unread, newArriving(0, conflict.ConflictID))
		}
	}
}

func (d *Document) fillConflicts() {
	for i, conflict := range d.shared.State.Conflicts {
		d.shared.State.Conflicts[i].Other = d.others[conflict.ConflictID]
	}
}

func pieceEnd(text rope.Rope, start int64) int64 {
	return text.Boundary(min(start+pieceSize, text.Size()))
}

// For changes this client made itself, which fit the text they were made to.
func mustApply(text rope.Rope, changes []protocol.Change) rope.Rope {
	applied, err := protocol.Apply(text, changes)
	if err != nil {
		panic(err)
	}
	return applied
}

// MarshalKept writes what Kept returned.
func MarshalKept(kept []KeptDocument) ([]byte, error) {
	body, err := json.Marshal(kept)
	if err != nil {
		return nil, fmt.Errorf("encoding unanswered edits: %w", err)
	}
	return body, nil
}

// UnmarshalKept reads it back.
func UnmarshalKept(body []byte) ([]KeptDocument, error) {
	var kept []KeptDocument
	if err := json.Unmarshal(body, &kept); err != nil {
		return nil, fmt.Errorf("decoding unanswered edits: %w", err)
	}
	for _, document := range kept {
		if err := document.check(); err != nil {
			return nil, fmt.Errorf("decoding unanswered edits: %w", err)
		}
	}
	return kept, nil
}
