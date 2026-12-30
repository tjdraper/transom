package documents

import (
	"context"
	"crypto/rand"
	"slices"
	"time"

	"github.com/tjdraper/transom/Runner/internal/merging"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/rope"
)

// Open follows a file, and answers with its text, or with what changed since the text the client has.
func (c *Client) Open(ctx context.Context, asked protocol.OpenDocument, answer Answer[protocol.OpenDocumentResult]) {
	s := c.store
	var none protocol.OpenDocumentResult
	defer s.tellOfList()
	d, refusal := c.current(ctx, asked)
	if refusal != nil {
		answer(none, refusal)
		return
	}
	if !d.image.HasText && asked.Have == nil {
		answer(none, noFile())
		s.release(d)
		return
	}
	if limit := s.limit(d, c.isLocal, asked.Largest); d.image.HasText && asked.Have == nil {
		if refusal := limit(d.image.Text.Size()); refusal != nil {
			answer(none, refusal)
			s.release(d)
			return
		}
	}
	from, isShared, refusal := c.sharedWith(d, asked.Have)
	if refusal != nil {
		answer(none, refusal)
		s.release(d)
		return
	}
	f := c.follow(d)
	if d.unwatch == nil {
		s.follow(d)
	}
	room := roomInMessage()
	image := &d.image
	result := protocol.OpenDocumentResult{
		DocumentID: f.id, Version: image.Version, Size: image.Text.Size(), Lines: image.Text.Newlines() + 1,
		State: d.state(f, room),
	}
	switch {
	case !image.HasText:
		result.Text = protocol.SentText{Sent: true}
	case isShared:
		text, _ := image.at(from)
		changes := d.fitting(f, merging.Changes(text, image.Text), room)
		result.From, result.Changes = &from, &changes
	default:
		end := image.Text.Boundary(min(firstPiece, image.Text.Size()))
		result.Text = protocol.Text(image.Text.Slice(0, end).String())
		f.willRead(image.Version, image.Text, end)
	}
	answer(result, nil)
	if asked.Have == nil {
		// A client that has it already is only back, or was started again.
		s.noteOpened(d)
	}
	s.release(d)
}

// current finds the document a client means, and brings it up to date with its file. One that can't be
// read now is still given when it has a text.
func (c *Client) current(ctx context.Context, asked protocol.OpenDocument) (*document, *protocol.Error) {
	for {
		d, isByPath, refusal := c.find(ctx, asked)
		if refusal != nil {
			return nil, refusal
		}
		before := d.image.Path
		refusal = c.store.refreshWithin(ctx, d, c.store.limit(d, c.isLocal, asked.Largest))
		if refusal != nil && (!d.image.HasText || ctx.Err() != nil) {
			c.store.release(d)
			return nil, refusal
		}
		if !isByPath || d.image.Path == before {
			return d, nil
		}
		// Its file was renamed, and another has the path the client asked for.
		c.store.release(d)
	}
}

func noFile() *protocol.Error {
	return protocol.NotFound("path", "There's nothing at that path.")
}

// find locks the document a client means. An ID the runner knows wins over the path, so edits follow a
// file that was renamed.
func (c *Client) find(ctx context.Context, asked protocol.OpenDocument) (d *document, isByPath bool, refusal *protocol.Error) {
	if asked.Have != nil {
		if d, _, refusal := c.take(asked.Have.DocumentID); refusal == nil {
			return d, false, nil
		}
	}
	d, isThere, refusal := c.store.open(ctx, asked.Path)
	if refusal != nil {
		return nil, true, refusal
	}
	if !isThere && d.image.Version == 0 && asked.Have == nil {
		c.store.release(d)
		return nil, true, noFile()
	}
	return d, true, nil
}

// sharedWith finds the version whose text the client has. When what the client says of the document
// can't be true, the runner's own copy is an older one, and the document gets another ID.
func (c *Client) sharedWith(d *document, have *protocol.Have) (from protocol.Version, isShared bool, refusal *protocol.Error) {
	if have == nil || !d.image.HasText {
		if have != nil && have.DocumentID == d.image.ID && have.Version > d.image.Highest {
			return 0, false, c.store.rename(d)
		}
		return 0, false, nil
	}
	if have.DocumentID == d.image.ID || c.knows(d, have.DocumentID) {
		text, ok := d.image.at(have.Version)
		if ok && isHad(text, have) {
			return have.Version, true, nil
		}
		if ok || have.Version > d.image.Highest {
			if refusal := c.store.rename(d); refusal != nil {
				return 0, false, refusal
			}
		}
	}
	if have.Hash == "" {
		return 0, false, nil
	}
	if hashOf(d.image.Text) == have.Hash {
		return d.image.Version, true, nil
	}
	if d.image.HasBase && hashOf(d.image.Base) == have.Hash {
		next := d.image.draft()
		from = next.Highest + 1
		err := next.do(operation{Kind: branch, Version: from, From: next.Version, Changes: merging.Changes(next.Text, next.Base)})
		if err != nil {
			return 0, false, protocol.Failed()
		}
		return from, true, c.store.keep(d, next)
	}
	return 0, false, nil
}

// isHad reports whether a text is the one a client says it has.
func isHad(text rope.Rope, have *protocol.Have) bool {
	if have.Hash == "" {
		return have.Size != nil && *have.Size == text.Size()
	}
	return hashOf(text) == have.Hash
}

func (c *Client) knows(d *document, id string) bool {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.following[id] != nil && c.following[id].document == d
}

// rename gives a document another ID. Whoever has it open keeps the one they know.
func (s *Store) rename(d *document) *protocol.Error {
	old := d.image.ID
	next := d.image.draft()
	next.ID, next.isWhole = newID(), true
	s.mu.Lock()
	s.byID[next.ID] = d
	s.mu.Unlock()
	refusal := s.keep(d, next, old)
	s.mu.Lock()
	defer s.mu.Unlock()
	if refusal != nil {
		delete(s.byID, next.ID)
		return refusal
	}
	delete(s.byID, old)
	s.log.Warn("a client has a newer copy of a document than the runner, so the document has a new ID")
	return nil
}

// upload is a text a client is giving back, in pieces.
type upload struct {
	documentID string
	text       rope.Builder
	size       int64
}

// Upload takes a text that the runner no longer has.
func (c *Client) Upload(asked protocol.UploadDocument, answer Answer[protocol.UploadDocumentResult]) {
	var none protocol.UploadDocumentResult
	text, id, refusal := c.gather(asked, c.store.mostFor(nil, c.isLocal))
	if refusal != nil {
		answer(none, refusal)
		return
	}
	if !asked.Done {
		answer(protocol.UploadDocumentResult{UploadID: id}, nil)
		return
	}
	d, f, refusal := c.take(asked.DocumentID)
	if refusal != nil {
		answer(none, refusal)
		return
	}
	before := d.image.Version
	var version protocol.Version
	var changes []protocol.Change
	if asked.Keep {
		version, changes, refusal = c.keepText(d, text, asked)
	} else {
		version, refusal = c.store.addBranch(d, text)
	}
	if refusal != nil {
		answer(none, refusal)
		c.store.release(d)
		return
	}
	result, refusal := d.edited(f, version)
	answer(protocol.UploadDocumentResult{Version: result.Version, State: &result.State, Merged: result.Merged}, refusal)
	if asked.Keep && refusal == nil {
		d.tell(f, before, changes, c.device())
	}
	c.store.release(d)
	c.store.tellOfList()
}

func (c *Client) gather(asked protocol.UploadDocument, most int64) (text rope.Rope, id string, refusal *protocol.Error) {
	if len(asked.Text) > pieceAtMost {
		return rope.Rope{}, "", protocol.InvalidParams()
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	gathered := &upload{documentID: asked.DocumentID}
	id = asked.UploadID
	if id == "" {
		id = "u_" + rand.Text()[:12]
	} else if gathered = c.uploads[id]; gathered == nil || gathered.documentID != asked.DocumentID {
		return rope.Rope{}, "", protocol.NotFound("upload", "There's no such upload.")
	}
	if gathered.size += int64(len(asked.Text)); gathered.size > most {
		delete(c.uploads, id)
		return rope.Rope{}, "", protocol.TooLarge(gathered.size, most)
	}
	gathered.text.Add(asked.Text)
	if !asked.Done {
		c.uploads[id] = gathered
		return rope.Rope{}, id, nil
	}
	delete(c.uploads, id)
	return gathered.text.Rope(), id, nil
}

// addBranch remembers a text that a client's edits are made to.
func (s *Store) addBranch(d *document, text rope.Rope) (protocol.Version, *protocol.Error) {
	if d.image.HasText && rope.Equal(text, d.image.Text) {
		return d.image.Version, nil
	}
	next := d.image.draft()
	if !next.HasText {
		// There's nothing to merge with, but the edits still need a text to be made to.
		next.HasText, next.HasBase, next.isWhole = true, true, true
	}
	version := next.Highest + 1
	if next.do(operation{Kind: branch, Version: version, From: next.Version, Changes: merging.Changes(next.Text, text)}) != nil {
		return 0, protocol.Failed()
	}
	return version, s.keep(d, next)
}

// keepText puts a client's text in the document, for a client that may have the only copy. What was
// there becomes the other side of a conflict.
func (c *Client) keepText(d *document, text rope.Rope, asked protocol.UploadDocument) (protocol.Version, []protocol.Change, *protocol.Error) {
	next := d.image.draft()
	before := next.Text
	var changes []protocol.Change
	var conflicts []conflict
	if next.HasText {
		changes = merging.Changes(before, text)
		for _, at := range merging.Differences(text, before) {
			who := d.image.whoChanged(at.TheirStart, at.TheirEnd, 0, c.name)
			conflicts = append(conflicts, d.image.conflictWith(at, before, who))
		}
	} else {
		changes = merging.Changes(rope.Rope{}, text)
		next.HasText, next.isWhole = true, true
		next.HasBase, next.IsUnsaved = !asked.Unsaved, asked.Unsaved
	}
	if next.advance(next.Highest+1, changes, c.device()) != nil {
		return 0, nil, protocol.Failed()
	}
	if !d.image.HasText && next.HasBase && next.do(operation{Kind: saved}) != nil {
		return 0, nil, protocol.Failed()
	}
	conflicts = append(conflicts, c.givenConflicts(text, asked.Conflicts)...)
	for _, given := range withoutSettled(conflicts, text) {
		isKnown := slices.ContainsFunc(next.Conflicts, func(known conflict) bool {
			return known.Start == given.Start && known.End == given.End && *known.Other == *given.Other
		})
		if !isKnown {
			next.Conflicts = append(next.Conflicts, given)
		}
	}
	next.Conflicts = inOrder(next.Conflicts)
	next.ChangedAt = time.Now().UTC()
	return next.Version, changes, c.store.keep(d, next)
}

// givenConflicts are the ones a client brought back. One whose place doesn't fit goes to the nearest
// line.
func (c *Client) givenConflicts(text rope.Rope, given []protocol.Conflict) []conflict {
	var conflicts []conflict
	for _, one := range given {
		if one.Other.Text == nil {
			// The client never got its text either.
			continue
		}
		start := lineStart(text, one.Start)
		end := start
		if one.End > one.Start {
			end = lineEnd(text, start, one.End)
		}
		from := one.From
		if from.Kind != "device" {
			// The file isn't known to have it any more.
			from = c.device()
		}
		conflicts = append(conflicts, newConflict(start, end, *one.Other.Text, from))
	}
	return conflicts
}
