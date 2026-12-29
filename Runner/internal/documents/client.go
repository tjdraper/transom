package documents

import (
	"slices"
	"strings"
	"sync"
	"unicode/utf8"

	"github.com/tjdraper/transom/Runner/internal/merging"
	"github.com/tjdraper/transom/Runner/internal/protocol"
)

const (
	// firstPiece is how much of a text comes with opening it.
	firstPiece = 256 << 10
	// pieceAtMost is how much can be asked for, or given, at a time.
	pieceAtMost = 1 << 20

	// answerRoom is what a message needs besides texts and changes.
	answerRoom = 64 << 10
	// conflictRoom is what a conflict needs besides its other text.
	conflictRoom = 256
	// changeRoom is what a change needs besides its text.
	changeRoom = 64
)

// Answer sends a request's answer. It's called before anything else happens to the documents it's
// about, so a client hears everything in order, and mustn't wait.
type Answer[Result any] func(Result, *protocol.Error)

// Client is one connection's view of the documents.
type Client struct {
	store *Store
	name  string
	// notify mustn't wait.
	notify func(method string, params any)

	mu        sync.Mutex
	following map[string]*following
	uploads   map[string]*upload
}

// following is a document that a client has open. The document's lock is for everything in it.
type following struct {
	client   *Client
	document *document
	// id is what the client knows the document by. The document can have got a new one since.
	id string
	// told are the conflicts whose other text the client has been sent.
	told map[string]bool
	// unread are versions the client is reading in pieces.
	unread map[protocol.Version]*unread
}

// unread is a text the client hasn't read all of.
type unread struct {
	text string
	// left are the parts it hasn't, in order.
	left [][2]int
}

// NewClient makes one for a device with a name.
func (s *Store) NewClient(name string, notify func(method string, params any)) *Client {
	return &Client{store: s, name: name, notify: notify, following: map[string]*following{}, uploads: map[string]*upload{}}
}

// Leave stops following everything, once none of the client's requests is running.
func (c *Client) Leave() {
	c.mu.Lock()
	left := c.following
	c.following, c.uploads = map[string]*following{}, map[string]*upload{}
	c.mu.Unlock()
	for _, f := range left {
		f.document.mu.Lock()
		f.stop()
		c.store.release(f.document)
	}
}

func (c *Client) device() protocol.Source {
	return protocol.Source{Kind: "device", Name: c.name}
}

// take locks the document the client knows by an ID, whether or not it has it open.
func (c *Client) take(id string) (*document, *following, *protocol.Error) {
	c.mu.Lock()
	f := c.following[id]
	c.mu.Unlock()
	if f == nil {
		document, refusal := c.store.known(id)
		return document, nil, refusal
	}
	f.document.mu.Lock()
	return f.document, f, nil
}

// follow needs the document's lock.
func (c *Client) follow(d *document) *following {
	for f := range d.followers {
		if f.client == c {
			// Opening it again starts over with what the client is sent.
			f.told, f.unread = map[string]bool{}, map[protocol.Version]*unread{}
			c.mu.Lock()
			delete(c.following, f.id)
			f.id = d.image.ID
			c.following[f.id] = f
			c.mu.Unlock()
			return f
		}
	}
	f := &following{client: c, document: d, id: d.image.ID, told: map[string]bool{}, unread: map[protocol.Version]*unread{}}
	d.followers[f] = struct{}{}
	c.mu.Lock()
	c.following[f.id] = f
	c.mu.Unlock()
	return f
}

// stop needs the document's lock.
func (f *following) stop() {
	delete(f.document.followers, f)
	if len(f.document.followers) == 0 && f.document.unwatch != nil {
		f.document.unwatch()
		f.document.unwatch = nil
	}
}

// Close stops following a document. Its unsaved edits stay.
func (c *Client) Close(id string, answer Answer[protocol.Empty]) {
	c.mu.Lock()
	f := c.following[id]
	delete(c.following, id)
	c.mu.Unlock()
	if f == nil {
		answer(protocol.Empty{}, noDocument())
		return
	}
	f.document.mu.Lock()
	f.stop()
	answer(protocol.Empty{}, nil)
	c.store.release(f.document)
}

// state is what a client is told of a document besides its text. A nil f is for a client that doesn't
// have it open. room is what the message has left, and state takes what it uses of it.
func (d *document) state(f *following, room *int) protocol.DocumentState {
	image := &d.image
	state := protocol.DocumentState{
		Path: image.Path, File: "present", Writable: d.isWritable, Encoding: image.Encoding, Unsaved: image.isUnsaved(),
		Conflicts: []protocol.Conflict{},
	}
	if image.IsMissing {
		state.File = "missing"
	}
	*room -= conflictRoom * len(image.Conflicts)
	for _, conflict := range image.Conflicts {
		sent := protocol.Conflict{ConflictID: conflict.ID, Start: conflict.Start, End: conflict.End, From: conflict.From}
		if f == nil || !f.told[conflict.ID] {
			sent.Other = protocol.SentText{Sent: true}
			if size := encodedSize(*conflict.Other); len(*conflict.Other) <= pieceAtMost && size <= *room {
				sent.Other.Text = conflict.Other
				*room -= size
			}
			if f != nil {
				f.told[conflict.ID] = true
			}
		}
		state.Conflicts = append(state.Conflicts, sent)
	}
	return state
}

func roomInMessage() *int {
	room := protocol.MaxMessageSize - answerRoom
	return &room
}

// fitting is the changes to the document's current text, or nil when they're too many to send. The
// client reads the whole of it then.
func (d *document) fitting(f *following, changes []protocol.Change, room *int) []protocol.Change {
	size := 0
	for _, change := range changes {
		size += changeRoom + encodedSize(change.Text)
	}
	if size > *room {
		if f != nil {
			f.willRead(d.image.Version, d.image.Text, 0)
		}
		return nil
	}
	*room -= size
	if changes == nil {
		return []protocol.Change{}
	}
	return changes
}

// encodedSize is how long a text is as JSON.
func encodedSize(text string) int {
	size := len(text) + 2
	for i := range len(text) {
		switch b := text[i]; {
		case b < 0x20, b == '<', b == '>', b == '&', b == 0x7F:
			size += 5
		case b == '"', b == '\\':
			size++
		case b == 0xE2 && strings.HasPrefix(text[i:], "\u2028"), b == 0xE2 && strings.HasPrefix(text[i:], "\u2029"):
			size += 3
		}
	}
	return size
}

// tell tells everyone else who has the document open what changed. changes take the version from to
// the current one.
func (d *document) tell(except *following, from protocol.Version, changes []protocol.Change, by protocol.Source) {
	if by.Kind == "command" {
		by.Name = ""
	}
	for f := range d.followers {
		if f == except {
			continue
		}
		room := roomInMessage()
		state := d.state(f, room)
		f.client.notify("document/changed", protocol.DocumentChanged{
			DocumentID: f.id, From: from, Version: d.image.Version, Changes: d.fitting(f, changes, room), By: by, State: state,
		})
	}
}

// edited answers a client whose text is at a version, with what takes it to the current one.
func (d *document) edited(f *following, version protocol.Version) (protocol.EditDocumentResult, *protocol.Error) {
	// The state comes last, since a conflict's other text counts as sent once it's in one.
	text, ok := d.image.at(version)
	if !ok {
		return protocol.EditDocumentResult{}, protocol.VersionGone()
	}
	room := roomInMessage()
	result := protocol.EditDocumentResult{Version: version, State: d.state(f, room)}
	if version == d.image.Version {
		return result, nil
	}
	result.Merged = &protocol.Merged{Version: d.image.Version, Changes: d.fitting(f, merging.Changes(text, d.image.Text), room)}
	return result, nil
}

func (f *following) willRead(version protocol.Version, text string, from int) {
	if from < len(text) {
		f.unread[version] = &unread{text: text, left: [][2]int{{from, len(text)}}}
	}
}

// hasRead takes a part off what's left, and lets go of the text once there's nothing.
func (f *following) hasRead(version protocol.Version, start, end int) {
	reading := f.unread[version]
	if reading == nil {
		return
	}
	var left [][2]int
	for _, part := range reading.left {
		if start > part[0] {
			left = append(left, [2]int{part[0], min(part[1], start)})
		}
		if end < part[1] {
			left = append(left, [2]int{max(part[0], end), part[1]})
		}
	}
	reading.left = slices.DeleteFunc(left, func(part [2]int) bool { return part[0] >= part[1] })
	if len(reading.left) == 0 {
		delete(f.unread, version)
	}
}

// Read answers document/read.
func (c *Client) Read(asked protocol.ReadDocument) (protocol.ReadDocumentResult, *protocol.Error) {
	var none protocol.ReadDocumentResult
	if asked.Offset < 0 || asked.Length <= 0 || asked.Length > pieceAtMost {
		return none, protocol.InvalidParams()
	}
	d, f, refusal := c.take(asked.DocumentID)
	if refusal != nil {
		return none, refusal
	}
	text, refusal := d.readable(f, asked)
	start := int(asked.Offset)
	if refusal == nil && (start > len(text) || (start < len(text) && !utf8.RuneStart(text[start]))) {
		refusal = protocol.InvalidParams()
	}
	if refusal != nil {
		c.store.release(d)
		return none, refusal
	}
	end := pieceEnd(text, start, int(asked.Length))
	if f != nil && asked.ConflictID == "" {
		f.hasRead(asked.Version, start, end)
	}
	c.store.release(d)
	return protocol.ReadDocumentResult{Text: text[start:end], Size: int64(len(text)), Line: int64(strings.Count(text[:start], "\n"))}, nil
}

func (d *document) readable(f *following, asked protocol.ReadDocument) (string, *protocol.Error) {
	if asked.ConflictID != "" {
		for _, conflict := range d.image.Conflicts {
			if conflict.ID == asked.ConflictID {
				return *conflict.Other, nil
			}
		}
		// It was settled, or replaced by another.
		return "", protocol.OutOfDate()
	}
	if f != nil && f.unread[asked.Version] != nil {
		return f.unread[asked.Version].text, nil
	}
	if text, ok := d.image.at(asked.Version); ok {
		return text, nil
	}
	return "", protocol.VersionGone()
}

// pieceEnd is where a piece ends that's no longer than length, between code points. It has at least
// one.
func pieceEnd(text string, start, length int) int {
	end := min(start+length, len(text))
	for end > start && end < len(text) && !utf8.RuneStart(text[end]) {
		end--
	}
	if end == start && start < len(text) {
		_, size := utf8.DecodeRuneInString(text[start:])
		end += size
	}
	return end
}
