package documents

import (
	"context"
	"io"
	"math"
	"os"
	"time"

	"github.com/tjdraper/transom/Runner/internal/merging"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/rope"
	"github.com/tjdraper/transom/Runner/internal/saving"
	"github.com/tjdraper/transom/Runner/internal/textencoding"
)

// isLateWithin is how long a program that opened a file has to write to it, once a save has put
// another in its place.
const isLateWithin = 250 * time.Millisecond

// takeLate looks once more at a file that a save replaced. What a program wrote to it after that is
// nowhere else, so it's merged into the document, as unsaved edits.
func (s *Store) takeLate(d *document, old *os.File, last image) {
	defer func() { _ = old.Close() }()
	for known, giveUp := last.Identity, time.Now().Add(settlesWithin); ; {
		time.Sleep(isLateWithin)
		info, err := old.Stat()
		if err != nil {
			return
		}
		now := saving.IdentityOf(info)
		if now == known || time.Now().After(giveUp) {
			// One that was only emptied was about to be written, by a program that never got to it.
			if now == last.Identity || now.Size == 0 || now.Size > s.mostFor(d, false) {
				return
			}
			break
		}
		// It may not be done yet.
		known = now
	}
	data, err := readAll(io.NewSectionReader(old, 0, math.MaxInt64))
	if err != nil {
		return
	}
	text, isText := textencoding.DecodeAs(data, last.FileEncoding)
	if !isText {
		if text, _, isText = textencoding.Decode(data); !isText {
			return
		}
	}
	if rope.Equal(text, last.Base) {
		return
	}
	s.log.Info("a program wrote to a file just as it was replaced, so its text is merged")

	d.mu.Lock()
	defer s.tellOfList()
	defer s.release(d)
	if d.isForgotten || (s.refresh(context.Background(), d) != nil && !d.image.HasText) || !d.image.HasText {
		return
	}
	before := d.image
	next := before.draft()
	merged := merging.Merge(last.Base, before.Text, text)
	changes := merging.Changes(before.Text, merged.Text)
	by := protocol.Source{Kind: "file"}
	if len(changes) > 0 && next.advance(next.Highest+1, changes, by) != nil {
		return
	}
	for _, at := range merged.Conflicts {
		// The file has something else now, so this isn't a conflict with it.
		who := protocol.Source{Kind: "device", Name: s.name}
		next.Conflicts = append(next.Conflicts, newConflict(at.Start, at.End, between(text, at.TheirStart, at.TheirEnd), who))
	}
	next.Conflicts = inOrder(next.Conflicts)
	next.ChangedAt = time.Now().UTC()
	if s.keep(d, next) == nil && isTold(&before, &d.image) {
		d.tell(nil, before.Version, changes, by)
	}
}
