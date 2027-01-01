package documents

import (
	"encoding/base64"
	"fmt"
	"slices"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/rope"
	"github.com/tjdraper/transom/Runner/internal/saving"
)

const (
	// versionsAtMost and changesAtMost are how much of a document's past is kept. A client that edits
	// a version older than that gives the runner its text back.
	versionsAtMost = 1000
	changesAtMost  = 16 << 20
)

// image is a document at one moment. One that's in use is never changed: it's copied, and the copy
// takes its place once the journal has what changed.
type image struct {
	details
	texts
}

// details are everything but the texts. The journal has all of them each time any changes.
type details struct {
	ID      string           `json:"id"`
	Path    string           `json:"path"`
	Version protocol.Version `json:"version"`
	// Highest is the last version made, which can be one that only a client has.
	Highest protocol.Version `json:"highest"`
	// Hash is the text's, which is all that's kept of a document at rest. It's empty when there's no text,
	// and when HasUnknownHash.
	Hash string `json:"hash,omitempty"`
	// HasUnknownHash is for a text that has changed since, and for a large one, which would take too long
	// to read again just for this. Reading its file then gives it a new version, unless that's unchanged.
	HasUnknownHash bool `json:"hasUnknownHash,omitempty"`

	IsMissing bool `json:"isMissing,omitempty"`
	// IsScratch is for a document that's in no file until it's saved as one. It's always missing.
	IsScratch bool `json:"isScratch,omitempty"`

	Encoding     string `json:"encoding"`
	FileEncoding string `json:"fileEncoding"`
	// IsChosen is whether a person chose the file's encoding, so it isn't worked out again.
	IsChosen bool `json:"isChosen,omitempty"`

	// Identity and Revision are the file's when it was last read or written.
	Identity saving.Identity `json:"identity"`
	Revision string          `json:"revision,omitempty"`
	// HasSeveralNames is whether the file has hard links, so finding it elsewhere doesn't mean that it
	// was renamed.
	HasSeveralNames bool `json:"hasSeveralNames,omitempty"`

	ChangedAt time.Time `json:"changedAt"`
	// OpenedAt is when somebody last opened it.
	OpenedAt time.Time `json:"openedAt,omitzero"`

	// HasText is false for a document that's at rest, or that nobody has any text for.
	HasText bool `json:"hasText,omitempty"`
	// HasBase is false when the runner doesn't know what the file had. IsUnsaved then says whether the
	// text is unsaved.
	HasBase   bool       `json:"hasBase,omitempty"`
	IsUnsaved bool       `json:"isUnsaved,omitempty"`
	Conflicts []conflict `json:"conflicts,omitempty"`

	// Partial is a file that a save was about to make beside this one.
	Partial string `json:"partial,omitempty"`
}

// texts are what's kept of a document that has something to lose, and of one somebody has open.
type texts struct {
	Text rope.Rope
	// Base is the file's text as it was last read or written.
	Base rope.Rope
	// Writing is what's being written over the file in place.
	Writing *writing
	Past    []past
	Edits   []madeEdit

	// source is what large texts are kept as parts of.
	source *source
}

type writing struct {
	Text     rope.Rope
	Encoding string
}

// past is a version that isn't the current one, as the changes that make it from another. For one that
// was current, that's the version after it, and for one only a client had, the one before.
type past struct {
	Version protocol.Version  `json:"version"`
	From    protocol.Version  `json:"from"`
	Changes []protocol.Change `json:"changes"`
	// By is who made the version after it.
	By protocol.Source `json:"by"`
}

func (p past) isBranch() bool {
	return p.From < p.Version
}

type madeEdit struct {
	ID      string           `json:"id"`
	Version protocol.Version `json:"version"`
}

// conflict is one of §9 of the spec.
type conflict struct {
	ID    string              `json:"id"`
	Start protocol.ByteOffset `json:"start"`
	End   protocol.ByteOffset `json:"end"`
	// Other is left out of the journal once the journal has it.
	Other *string         `json:"other,omitempty"`
	From  protocol.Source `json:"from"`
	// FileStart and FileEnd are where the lines are in Base, for a conflict with the file.
	FileStart protocol.ByteOffset `json:"fileStart,omitempty"`
	FileEnd   protocol.ByteOffset `json:"fileEnd,omitempty"`
}

func (c conflict) isFromFile() bool {
	return c.From.Kind == "file"
}

func (i *image) isUnsaved() bool {
	switch {
	case !i.HasText:
		return false
	case i.IsScratch:
		return true
	case !i.HasBase:
		return i.IsUnsaved
	default:
		return i.Encoding != i.FileEncoding || !rope.Equal(i.Text, i.Base)
	}
}

// hasSomethingToLose is whether any of it is nowhere but here.
func (i *image) hasSomethingToLose() bool {
	return i.isUnsaved() || len(i.Conflicts) > 0 || i.Writing != nil
}

// atRest is a document with nothing to lose, as it's kept while nobody has it open. Only a small one's
// hash is worked out for it.
func (i image) atRest(small int64) image {
	if i.HasText && i.HasUnknownHash && i.Text.Size() <= small {
		i.Hash, i.HasUnknownHash = hashOf(i.Text), false
	}
	i.HasText, i.HasBase, i.IsUnsaved, i.texts = false, false, false, texts{}
	return i
}

func hashOf(text rope.Rope) string {
	hash := text.Hash()
	return base64.StdEncoding.EncodeToString(hash[:])
}

// at is the text of a version, if it's still known.
func (i *image) at(version protocol.Version) (rope.Rope, bool) {
	if !i.HasText {
		return rope.Rope{}, false
	}
	if version == i.Version {
		return i.Text, true
	}
	known := make(map[protocol.Version]past, len(i.Past))
	for _, version := range i.Past {
		known[version.Version] = version
	}
	var steps []past
	for version != i.Version {
		step, ok := known[version]
		if !ok || len(steps) > len(known) {
			return rope.Rope{}, false
		}
		steps = append(steps, step)
		version = step.From
	}
	var changes []protocol.Change
	for _, step := range slices.Backward(steps) {
		changes = protocol.Compose(changes, step.Changes)
	}
	text, err := protocol.Apply(i.Text, changes)
	return text, err == nil
}

// editMade finds the version an edit made.
func (i *image) editMade(id string) (protocol.Version, bool) {
	for _, edit := range slices.Backward(i.Edits) {
		if edit.ID == id {
			return edit.Version, true
		}
	}
	return 0, false
}

// The kinds of operation. Reading the journal does the same ones again, so what's on disk can't come
// to say something else than what's in memory.
const (
	// advance makes the changes to the text, which is Version from then on.
	advance = "advance"
	// branch remembers a version that only a client has, made from another.
	branch = "branch"
	// madeBy remembers which version an edit made.
	madeBy = "madeBy"
	// rebase makes the changes to the file's text.
	rebase = "rebase"
	// saved is that the file has the text now.
	saved = "saved"
	// startWriting and stopWriting are around writing the file in place.
	startWriting = "startWriting"
	stopWriting  = "stopWriting"
)

type operation struct {
	Kind    string            `json:"kind"`
	Version protocol.Version  `json:"version,omitempty"`
	From    protocol.Version  `json:"from,omitempty"`
	Changes []protocol.Change `json:"changes,omitempty"`
	By      protocol.Source   `json:"by,omitzero"`
	EditID  string            `json:"editId,omitempty"`
}

// draft is a document's next image, and how it came about.
type draft struct {
	image

	operations []operation
	// isWhole is for when the texts were set, and not made from the ones before.
	isWhole bool
	// isMinor is for a change that loses nothing when the power goes out, so it isn't flushed.
	isMinor bool
}

func (i image) draft() *draft {
	i.Conflicts = slices.Clone(i.Conflicts)
	return &draft{image: i}
}

func (d *draft) do(next operation) error {
	if err := d.image.do(&d.details, next); err != nil {
		return err
	}
	d.operations = append(d.operations, next)
	return nil
}

func (t *texts) do(about *details, next operation) error {
	switch next.Kind {
	case advance:
		text, err := protocol.Apply(t.Text, next.Changes)
		if err != nil {
			return fmt.Errorf("changing the text: %w", err)
		}
		// It may have been only a client's until now.
		t.Past = slices.DeleteFunc(slices.Clone(t.Past), func(p past) bool { return p.Version == next.Version })
		if removedBy(next.Changes) > changesAtMost {
			// Going back past it would take more than is ever kept.
			t.Past = nil
		} else {
			t.Past = append(t.Past, past{Version: about.Version, From: next.Version, Changes: inverse(t.Text, next.Changes), By: next.By})
		}
		t.Text = text
		about.Hash, about.HasUnknownHash = "", true
		about.Version, about.Highest = next.Version, max(about.Highest, next.Version)
	case branch:
		t.Past = append(t.Past, past{Version: next.Version, From: next.From, Changes: next.Changes})
		about.Highest = max(about.Highest, next.Version)
	case madeBy:
		t.Edits = append(t.Edits, madeEdit{ID: next.EditID, Version: next.Version})
	case rebase:
		base, err := protocol.Apply(t.Base, next.Changes)
		if err != nil {
			return fmt.Errorf("changing the file's text: %w", err)
		}
		t.Base = base
	case saved:
		t.Base = t.Text
	case startWriting:
		t.Writing = &writing{Text: t.Text, Encoding: about.Encoding}
	case stopWriting:
		t.Writing = nil
	default:
		return fmt.Errorf("there's no operation %q", next.Kind)
	}
	t.forget(about.Version)
	return nil
}

// forget drops the oldest versions when there are too many, and the edits that made them.
func (t *texts) forget(current protocol.Version) {
	size := 0
	for _, version := range t.Past {
		for _, change := range version.Changes {
			size += len(change.Text)
		}
	}
	isShorter := len(t.Past) == 0
	for len(t.Past) > versionsAtMost || (size > changesAtMost && len(t.Past) > 0) {
		gone := map[protocol.Version]bool{t.Past[0].Version: true}
		// A client's own version can't be made without the one it was made from.
		t.Past = slices.DeleteFunc(slices.Clone(t.Past), func(p past) bool {
			if !gone[p.Version] && (!p.isBranch() || !gone[p.From]) {
				return false
			}
			gone[p.Version] = true
			for _, change := range p.Changes {
				size -= len(change.Text)
			}
			return true
		})
		isShorter = true
	}
	if !isShorter {
		return
	}
	known := map[protocol.Version]bool{current: true}
	for _, version := range t.Past {
		known[version.Version] = true
	}
	t.Edits = slices.DeleteFunc(slices.Clone(t.Edits), func(edit madeEdit) bool { return !known[edit.Version] })
}

func removedBy(changes []protocol.Change) protocol.ByteOffset {
	removed := protocol.ByteOffset(0)
	for _, change := range changes {
		removed += change.End - change.Start
	}
	return removed
}

// inverse takes the text that the changes make back to the one they were made to.
func inverse(text rope.Rope, changes []protocol.Change) []protocol.Change {
	back := make([]protocol.Change, 0, len(changes))
	moved := protocol.ByteOffset(0)
	for _, change := range changes {
		start := change.Start + moved
		end := start + protocol.ByteOffset(len(change.Text))
		back = append(back, protocol.Change{Start: start, End: end, Text: between(text, change.Start, change.End)})
		moved += protocol.ByteOffset(len(change.Text)) - (change.End - change.Start)
	}
	return back
}
