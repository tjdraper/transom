package documents

import (
	"crypto/rand"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"

	"github.com/tjdraper/transom/Runner/internal/rope"
	"github.com/tjdraper/transom/Runner/internal/saving"
	"github.com/tjdraper/transom/Runner/internal/textencoding"
)

// newAtMost is how much text that isn't in its source a document can have before it gets another, as a
// multiple of how large a small document is.
const newAtMost = 4

// source is a large text that a document's texts are kept as parts of, so that the journal has only what
// was typed. Before the journal has any of it, it's copied to a file in the data folder, which is used
// for as long as the document is open.
type source struct {
	rope.Source

	text rope.Rope
	// identity is the file's when it had this text, and nothing when it never did.
	identity saving.Identity
	encoding string

	// copied is nil until there's a copy. It's written with both the document's lock and the store's
	// keeping lock, and read with either.
	copied *copied
}

// copied is a file in the data folder.
type copied struct {
	name, encoding string
}

// savedSource is how the journal says where a copy is.
type savedSource struct {
	Name     string `json:"name"`
	Encoding string `json:"encoding"`
	Size     int64  `json:"size"`
}

func (s *source) saved() *savedSource {
	if s == nil || s.copied == nil {
		return nil
	}
	return &savedSource{Name: s.copied.name, Encoding: s.copied.encoding, Size: s.text.Size()}
}

// savedTexts are a document's texts as the journal has them, when it has all of them.
type savedTexts struct {
	Text    parts         `json:"text"`
	Base    parts         `json:"base"`
	Writing *savedWriting `json:"writing,omitempty"`
	Past    []past        `json:"past,omitempty"`
	Edits   []madeEdit    `json:"edits,omitempty"`
}

type savedWriting struct {
	Text     parts  `json:"text"`
	Encoding string `json:"encoding"`
}

// parts are written as one string when the text has no source.
type parts []rope.Part

func partsOf(text rope.Rope, from *source) parts {
	if from == nil {
		return parts{{Text: text.String()}}
	}
	return text.Parts(&from.Source)
}

// MarshalJSON writes a string or a list.
func (p parts) MarshalJSON() ([]byte, error) {
	if len(p) == 1 && p[0].Size == 0 {
		return encode(p[0].Text)
	}
	return encode([]rope.Part(p))
}

// UnmarshalJSON reads either.
func (p *parts) UnmarshalJSON(body []byte) error {
	var err error
	if len(body) > 0 && body[0] == '"' {
		*p = parts{{}}
		err = json.Unmarshal(body, &(*p)[0].Text)
	} else {
		err = json.Unmarshal(body, (*[]rope.Part)(p))
	}
	if err != nil {
		return fmt.Errorf("decoding a text: %w", err)
	}
	return nil
}

func (t *texts) saved() *savedTexts {
	saved := &savedTexts{Text: partsOf(t.Text, t.source), Base: partsOf(t.Base, t.source), Past: t.Past, Edits: t.Edits}
	if t.Writing != nil {
		saved.Writing = &savedWriting{Text: partsOf(t.Writing.Text, t.source), Encoding: t.Writing.Encoding}
	}
	return saved
}

// restored puts texts back together from a source, which small ones don't have.
func (t *savedTexts) restored(from *source) (texts, error) {
	var whole rope.Rope
	if from != nil {
		whole = from.text
	}
	isWhole := true
	restore := func(saved parts) rope.Rope {
		text, ok := rope.OfParts(saved, whole)
		isWhole = isWhole && ok
		return text
	}
	made := texts{Text: restore(t.Text), Base: restore(t.Base), Past: t.Past, Edits: t.Edits, source: from}
	if t.Writing != nil {
		made.Writing = &writing{Text: restore(t.Writing.Text), Encoding: t.Writing.Encoding}
	}
	if !isWhole {
		return texts{}, errors.New("a text has parts that its source doesn't")
	}
	return made, nil
}

// takeSource has the texts be parts of a new source, which has all of each that isn't like another.
func (t *texts) takeSource(identity saving.Identity, encoding string) {
	made := &source{identity: identity, encoding: encoding}
	all := []*rope.Rope{&t.Text, &t.Base}
	if t.Writing != nil {
		copied := *t.Writing
		t.Writing = &copied
		all = append(all, &t.Writing.Text)
	}
	starts := make([]int64, len(all))
	for i, text := range all {
		starts[i] = -1
		for j := range i {
			if rope.Equal(*text, *all[j]) {
				starts[i] = starts[j]
				break
			}
		}
		if starts[i] < 0 {
			starts[i] = made.text.Size()
			made.text = made.text.Append(*text)
		}
	}
	made.text = made.text.From(&made.Source)
	for i, text := range all {
		*text = made.text.Slice(starts[i], starts[i]+text.Size())
	}
	t.source = made
}

func (t *texts) isSmall(small int64) bool {
	return max(t.Text.Size(), t.Base.Size()) <= small
}

// newSize is how much text would be in the journal if it had all of the texts.
func (t *texts) newSize() int64 {
	if t.source == nil {
		return t.Text.Size() + t.Base.Size()
	}
	size := t.Text.NewSize(&t.source.Source) + t.Base.NewSize(&t.source.Source)
	if t.Writing != nil {
		size += t.Writing.Text.NewSize(&t.source.Source)
	}
	return size
}

// prepare sees to it that a large document's texts have a source, and that there's a copy of it before a
// record names it. It reads or writes all of a text at most once, and nothing waits for it but the
// document's own requests. It needs the document's lock.
func (s *Store) prepare(d *document, next *draft) error {
	if !next.HasText || (next.isSmall(s.small) && next.source == nil) {
		return nil
	}
	if !next.hasSomethingToLose() {
		// The file can only be cloned for a text that's known to be its own.
		identity := next.Identity
		if !next.HasBase || next.IsMissing {
			identity = saving.Identity{}
		}
		isOld := next.source == nil || (next.source.copied == nil && next.source.identity != identity)
		if isOld || next.newSize() > newAtMost*s.small {
			next.takeSource(identity, next.FileEncoding)
		}
		return nil
	}
	s.keeping.Lock()
	isKept := d.isKept
	s.keeping.Unlock()
	if int64(sizeOf(next.operations)) > s.small {
		next.isWhole = true
	}
	if !next.isWhole && isKept {
		return nil
	}
	if next.newSize() > newAtMost*s.small {
		next.takeSource(saving.Identity{}, textencoding.UTF8)
	}
	from := next.source
	if from == nil || from.copied != nil {
		return nil
	}
	var made *copied
	if !next.IsMissing && from.identity == next.Identity && next.Identity != (saving.Identity{}) {
		made = s.clone(from, next.Path)
	}
	if made == nil {
		var err error
		if made, err = s.copy(from.text); err != nil {
			return err
		}
	}
	s.keeping.Lock()
	defer s.keeping.Unlock()
	from.copied = made
	return nil
}

func sizeOf(operations []operation) int {
	size := 0
	for _, operation := range operations {
		for _, change := range operation.Changes {
			size += len(change.Text)
		}
	}
	return size
}

func (s *Store) copiesFolder() string {
	return filepath.Join(s.folder, "texts")
}

func nameOfCopy() string {
	return "t_" + rand.Text()[:16]
}

// copy writes a text to a file of its own, and returns once a power cut would leave it there.
func (s *Store) copy(text rope.Rope) (*copied, error) {
	if err := os.MkdirAll(s.copiesFolder(), 0o700); err != nil {
		return nil, fmt.Errorf("making the folder for texts: %w", withoutPath(err))
	}
	name := nameOfCopy()
	file, err := os.OpenFile(filepath.Join(s.copiesFolder(), name), os.O_RDWR|os.O_CREATE|os.O_EXCL, 0o600) //nolint:gosec // G304: the runner's own data folder.
	if err != nil {
		return nil, fmt.Errorf("making a copy of a text: %w", withoutPath(err))
	}
	_, err = text.WriteTo(file)
	if err == nil {
		err = file.Sync()
	}
	if closed := file.Close(); err == nil {
		err = closed
	}
	if err == nil {
		err = syncFolder(s.copiesFolder())
	}
	if err != nil {
		_ = os.Remove(filepath.Join(s.copiesFolder(), name))
		return nil, fmt.Errorf("copying a text: %w", withoutPath(err))
	}
	return &copied{name: name, encoding: textencoding.UTF8}, nil
}

func syncFolder(path string) error {
	folder, err := os.Open(path) //nolint:gosec // G304: the runner's own data folder.
	if err != nil {
		return err //nolint:wrapcheck // The caller says what failed.
	}
	return errors.Join(folder.Sync(), folder.Close())
}

// clone has the disk give the file a second name for the same bytes, which takes no time and no room.
// Few can, and only when the data folder is on the same one, so it gives nil when that didn't work.
func (s *Store) clone(from *source, path string) *copied {
	file, err := os.Open(path) //nolint:gosec // G304: a client can read any file its user can.
	if err != nil {
		return nil
	}
	defer func() { _ = file.Close() }()
	isSame := func() bool {
		info, err := file.Stat()
		return err == nil && saving.IdentityOf(info) == from.identity
	}
	if !isSame() || os.MkdirAll(s.copiesFolder(), 0o700) != nil {
		return nil
	}
	name := nameOfCopy()
	at := filepath.Join(s.copiesFolder(), name)
	if cloneFile(file, at) != nil {
		return nil
	}
	if !isSame() || syncFolder(s.copiesFolder()) != nil {
		_ = os.Remove(at)
		return nil
	}
	return &copied{name: name, encoding: from.encoding}
}

// removeCopies removes files that the journal no longer names, once a power cut couldn't bring back a
// record that does.
func (s *Store) removeCopies(names []string) {
	if len(names) == 0 {
		return
	}
	s.late.Go(func() {
		s.keeping.Lock()
		defer s.keeping.Unlock()
		if s.journal.Flush() != nil {
			// They're removed when the runner next starts.
			return
		}
		for _, name := range names {
			_ = os.Remove(filepath.Join(s.copiesFolder(), name))
		}
	})
}

// removeOtherCopies removes every file that no document has. It's for starting, when nothing else runs.
func (s *Store) removeOtherCopies() {
	needed := map[string]bool{}
	for _, document := range s.byID {
		if from := document.image.source; from != nil && from.copied != nil {
			needed[from.copied.name] = true
		}
	}
	entries, err := os.ReadDir(s.copiesFolder())
	if err != nil {
		return
	}
	for _, entry := range entries {
		if !needed[entry.Name()] {
			_ = os.Remove(filepath.Join(s.copiesFolder(), entry.Name()))
		}
	}
}

// openSource reads a copy again. A small document has none.
func (s *Store) openSource(saved *savedSource) (*source, error) {
	if saved == nil {
		return nil, nil //nolint:nilnil // Having none isn't a failure.
	}
	data, _, err := readWhole(filepath.Join(s.copiesFolder(), filepath.Base(saved.Name)), nil)
	if err != nil {
		return nil, fmt.Errorf("reading the text that edits were made to: %w", withoutPath(err))
	}
	text, ok := textencoding.DecodeAs(data, saved.Encoding)
	if !ok || text.Size() != saved.Size {
		return nil, errors.New("the text that edits were made to isn't as it was")
	}
	from := &source{encoding: saved.Encoding, copied: &copied{name: saved.Name, encoding: saved.Encoding}}
	from.text = text.From(&from.Source)
	return from, nil
}
