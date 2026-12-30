package documents

import (
	"context"
	"time"

	"github.com/tjdraper/transom/Runner/internal/merging"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/rope"
	"github.com/tjdraper/transom/Runner/internal/textencoding"
)

// Edit makes a client's changes to the version it had, and merges them when that isn't the current
// one.
func (c *Client) Edit(asked protocol.EditDocument, answer Answer[protocol.EditDocumentResult]) {
	var none protocol.EditDocumentResult
	d, f, refusal := c.take(asked.DocumentID)
	if refusal != nil {
		answer(none, refusal)
		return
	}
	before := d.image.Version
	version, changes, refusal := c.edit(d, asked)
	if refusal != nil {
		answer(none, refusal)
		c.store.release(d)
		return
	}
	answer(d.edited(f, version))
	if d.image.Version != before {
		d.tell(f, before, changes, c.device())
	}
	c.store.release(d)
	c.store.tellOfList()
}

// edit gives the version of the client's own text, and the changes to the document's.
func (c *Client) edit(d *document, asked protocol.EditDocument) (protocol.Version, []protocol.Change, *protocol.Error) {
	if asked.EditID == "" {
		return 0, nil, protocol.InvalidParams()
	}
	if version, ok := d.image.editMade(asked.EditID); ok {
		return version, nil, nil
	}
	base, ok := d.image.at(asked.Version)
	if !ok {
		return 0, nil, protocol.VersionGone()
	}
	mine, err := protocol.Apply(base, asked.Changes)
	if err != nil {
		return 0, nil, protocol.InvalidParams()
	}
	if len(asked.Changes) == 0 {
		return asked.Version, nil, nil
	}
	next := d.image.draft()
	version := next.Highest + 1
	next.ChangedAt = time.Now().UTC()
	changes := asked.Changes
	if asked.Version == next.Version {
		err = next.advance(version, changes, c.device())
	} else {
		changes, err = c.merge(next, base, mine, asked, version)
	}
	if err == nil {
		err = next.do(operation{Kind: madeBy, Version: version, EditID: asked.EditID})
	}
	if err != nil {
		return 0, nil, protocol.Failed()
	}
	return version, changes, c.store.keep(d, next)
}

// advance changes the text, and takes the conflicts along.
func (d *draft) advance(version protocol.Version, changes []protocol.Change, by protocol.Source) error {
	if err := d.do(operation{Kind: advance, Version: version, Changes: changes, By: by}); err != nil {
		return err
	}
	d.Conflicts = moveConflicts(d.Conflicts, changes, d.Text)
	return nil
}

// merge brings together a client's own text, which is to be version, and the document's.
func (c *Client) merge(
	next *draft, base, mine rope.Rope, asked protocol.EditDocument, version protocol.Version,
) ([]protocol.Change, error) {
	before := next.image
	merged := merging.Merge(base, mine, before.Text)
	changes := merging.Changes(before.Text, merged.Text)
	var err error
	if rope.Equal(merged.Text, mine) && len(changes) > 0 {
		// The client has the merged text already.
		err = next.advance(version, changes, c.device())
	} else {
		err = next.do(operation{Kind: branch, Version: version, From: asked.Version, Changes: asked.Changes})
		if err == nil && len(changes) > 0 {
			err = next.advance(version+1, changes, c.device())
		}
	}
	for _, at := range merged.Conflicts {
		who := before.whoChanged(at.TheirStart, at.TheirEnd, asked.Version, c.name)
		next.Conflicts = append(next.Conflicts, before.conflictWith(at, before.Text, who))
	}
	next.Conflicts = inOrder(next.Conflicts)
	return changes, err
}

// chosen is for what a person chose while looking at the text, which only the current version allows.
// It brings the document up to date with its file first.
func (c *Client) chosen(
	ctx context.Context, about protocol.DocumentVersion, answer Answer[protocol.EditDocumentResult],
	choose func(d *document) (changes []protocol.Change, refusal *protocol.Error),
) {
	var none protocol.EditDocumentResult
	d, f, refusal := c.take(about.DocumentID)
	if refusal != nil {
		answer(none, refusal)
		return
	}
	defer c.store.tellOfList()
	defer c.store.release(d)
	// A file that can't be read now doesn't keep anyone from settling what's here.
	_ = c.store.refresh(ctx, d)
	if about.Version != d.image.Version || !d.image.HasText {
		answer(none, protocol.OutOfDate())
		return
	}
	before := d.image
	changes, refusal := choose(d)
	if refusal != nil {
		answer(none, refusal)
		return
	}
	answer(d.edited(f, about.Version))
	if isTold(&before, &d.image) {
		d.tell(f, before.Version, changes, c.device())
	}
}

// Resolve settles conflicts, and makes the changes that takes, as one step.
func (c *Client) Resolve(ctx context.Context, asked protocol.ResolveConflicts, answer Answer[protocol.EditDocumentResult]) {
	about := protocol.DocumentVersion{DocumentID: asked.DocumentID, Version: asked.Version}
	c.chosen(ctx, about, answer, func(d *document) ([]protocol.Change, *protocol.Error) {
		settled := map[string]bool{}
		for _, id := range asked.ConflictIDs {
			settled[id] = true
		}
		next := d.image.draft()
		var kept []conflict
		for _, conflict := range next.Conflicts {
			if settled[conflict.ID] {
				delete(settled, conflict.ID)
			} else {
				kept = append(kept, conflict)
			}
		}
		if len(settled) > 0 {
			return nil, protocol.OutOfDate()
		}
		next.Conflicts = kept
		return c.store.change(d, next, asked.Changes, c.device())
	})
}

// change makes changes to a draft's text, if they change it, and commits it.
func (s *Store) change(d *document, next *draft, changes []protocol.Change, by protocol.Source) ([]protocol.Change, *protocol.Error) {
	text, err := protocol.Apply(next.Text, changes)
	if err != nil {
		return nil, protocol.InvalidParams()
	}
	if rope.Equal(text, next.Text) {
		changes = nil
	} else if err := next.advance(next.Highest+1, changes, by); err != nil {
		return nil, protocol.Failed()
	}
	next.ChangedAt = time.Now().UTC()
	return changes, s.keep(d, next)
}

// Revert throws away the unsaved edits and the conflicts.
func (c *Client) Revert(ctx context.Context, asked protocol.DocumentVersion, answer Answer[protocol.EditDocumentResult]) {
	c.chosen(ctx, asked, answer, func(d *document) ([]protocol.Change, *protocol.Error) {
		if !d.image.HasBase {
			// Nobody knows what the file had, so there's nothing to go back to.
			return nil, noFile()
		}
		next := d.image.draft()
		next.Conflicts, next.Encoding = nil, next.FileEncoding
		return c.store.change(d, next, merging.Changes(next.Text, next.Base), c.device())
	})
}

// SetEncoding changes the encoding the file is saved in, or reads it again as that one.
func (c *Client) SetEncoding(ctx context.Context, asked protocol.SetEncoding, answer Answer[protocol.EditDocumentResult]) {
	if !textencoding.IsKnown(asked.Encoding) {
		answer(protocol.EditDocumentResult{}, protocol.InvalidParams())
		return
	}
	about := protocol.DocumentVersion{DocumentID: asked.DocumentID, Version: asked.Version}
	c.chosen(ctx, about, answer, func(d *document) ([]protocol.Change, *protocol.Error) {
		next := d.image.draft()
		next.Encoding = asked.Encoding
		if !asked.Reread {
			next.ChangedAt = time.Now().UTC()
			return nil, c.store.keep(d, next)
		}
		if d.image.hasSomethingToLose() {
			return nil, protocol.HasUnsavedEdits()
		}
		if d.image.IsMissing {
			return nil, noFile()
		}
		data, _, fits := textencoding.Encode(next.Base, next.FileEncoding)
		text, ok := textencoding.DecodeAs(data, asked.Encoding)
		if !fits || !ok {
			return nil, protocol.NotText()
		}
		changes := merging.Changes(next.Text, text)
		if len(changes) > 0 {
			if next.advance(next.Highest+1, changes, protocol.Source{Kind: "file"}) != nil {
				return nil, protocol.Failed()
			}
		}
		if next.do(operation{Kind: saved}) != nil {
			return nil, protocol.Failed()
		}
		next.FileEncoding, next.IsChosen = asked.Encoding, true
		return changes, c.store.keep(d, next)
	})
}
