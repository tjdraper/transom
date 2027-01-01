package documents

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"slices"
)

// record is one entry in the journal. All of it happened, or none did.
type record struct {
	Documents []savedDocument `json:"documents,omitempty"`
	Forgotten []string        `json:"forgotten,omitempty"`
	Groups    []group         `json:"groups,omitempty"`
}

// savedDocument has the texts whole, or what was done to the ones from before, or neither, when the
// file has all there is.
type savedDocument struct {
	details

	Whole      *savedTexts `json:"whole,omitempty"`
	Operations []operation `json:"operations,omitempty"`
	// Source is the large text that Whole has parts of.
	Source   *savedSource `json:"source,omitempty"`
	IsAtRest bool         `json:"isAtRest,omitempty"`
}

func encode(value any) ([]byte, error) {
	var body bytes.Buffer
	encoder := json.NewEncoder(&body)
	encoder.SetEscapeHTML(false)
	if err := encoder.Encode(value); err != nil {
		return nil, fmt.Errorf("encoding a record: %w", err)
	}
	return body.Bytes(), nil
}

func (i image) saved(small int64) savedDocument {
	if !i.hasSomethingToLose() {
		return savedDocument{details: i.atRest(small).details, IsAtRest: true}
	}
	return savedDocument{details: i.details, Whole: i.texts.saved(), Source: i.source.saved()}
}

func (d *draft) saved(before *document, small int64) savedDocument {
	if d.isWhole || !before.isKept || !d.hasSomethingToLose() {
		return d.image.saved(small)
	}
	next := savedDocument{details: d.details, Operations: d.operations, Source: d.source.saved()}
	next.Conflicts = slices.Clone(d.Conflicts)
	for i := range next.Conflicts {
		isKnown := slices.ContainsFunc(before.image.Conflicts, func(c conflict) bool { return c.ID == next.Conflicts[i].ID })
		if isKnown {
			next.Conflicts[i].Other = nil
		}
	}
	return next
}

// history is what the journal has of a document, from the last record that has all of it.
type history []savedDocument

func (h history) with(next savedDocument) history {
	if next.IsAtRest || next.Whole != nil {
		return history{next}
	}
	return append(h, next)
}

// restored is the image that a document's records leave it with.
func (s *Store) restored(h history) (image, error) {
	last := h[len(h)-1]
	if last.IsAtRest {
		return image{details: last.details}, nil
	}
	if h[0].Whole == nil {
		return image{}, errors.New("the journal has edits to a text that it doesn't have")
	}
	from, err := s.openSource(last.Source)
	if err != nil {
		return image{}, err
	}
	whole, err := h[0].Whole.restored(from)
	if err != nil {
		return image{}, err
	}
	now := image{details: h[0].details, texts: whole}
	for _, next := range h[1:] {
		if now, err = now.after(next); err != nil {
			return image{}, err
		}
	}
	return now, nil
}

// after is the image that a record of what was done leaves.
func (i image) after(next savedDocument) (image, error) {
	now := image{details: i.details, texts: i.texts}
	for _, operation := range next.Operations {
		if err := now.do(&now.details, operation); err != nil {
			return image{}, err
		}
	}
	now.details = next.details
	now.Conflicts = slices.Clone(next.Conflicts)
	for at := range now.Conflicts {
		if now.Conflicts[at].Other != nil {
			continue
		}
		known := slices.IndexFunc(i.Conflicts, func(c conflict) bool { return c.ID == now.Conflicts[at].ID })
		if known < 0 {
			return image{}, errors.New("a conflict's other text is nowhere in the journal")
		}
		now.Conflicts[at].Other = i.Conflicts[known].Other
	}
	return now, nil
}

// take remembers what a record says, while the journal is read.
func (s *Store) take(histories map[string]history, body []byte) error {
	var next record
	if err := json.Unmarshal(body, &next); err != nil {
		return fmt.Errorf("decoding a record: %w", err)
	}
	for _, id := range next.Forgotten {
		delete(histories, id)
	}
	for _, document := range next.Documents {
		histories[document.ID] = histories[document.ID].with(document)
	}
	for _, group := range next.Groups {
		s.remember(group)
	}
	return nil
}

type step struct {
	document *document
	draft    *draft
}

// commit puts documents' next images in the journal, and then in use, as one step. A document with
// something to lose is flushed to disk first, and when that fails, nothing has changed.
func (s *Store) commit(steps []step, forgotten []string, groups ...group) error {
	for _, step := range steps {
		if err := s.prepare(step.document, step.draft); err != nil {
			s.log.Error("a text that was edited couldn't be kept", "error", err)
			s.removeCopies(unusedCopies(steps, nil))
			return err
		}
	}
	s.keeping.Lock()
	defer s.keeping.Unlock()
	next := record{Forgotten: forgotten, Groups: groups}
	isPrecious := len(groups) > 0
	for _, step := range steps {
		next.Documents = append(next.Documents, step.draft.saved(step.document, s.small))
		isPrecious = isPrecious || (step.draft.hasSomethingToLose() && !step.draft.isMinor)
	}
	body, err := encode(next)
	if err == nil && s.journal.IsBroken() {
		err = s.writeAfresh()
	}
	if err == nil {
		err = s.journal.Add(body, isPrecious)
	}
	if err != nil {
		s.log.Error("a change to documents couldn't be kept", "isPrecious", isPrecious, "error", err)
		if isPrecious {
			s.removeCopies(unusedCopies(steps, nil))
			return err
		}
	}
	before := make([]*source, len(steps))
	for i, step := range steps {
		before[i] = step.document.image.source
	}
	for _, step := range steps {
		before, after := &step.document.image, &step.draft.image
		if isListed(before) != isListed(after) || (isListed(after) && (before.Path != after.Path || before.IsScratch != after.IsScratch || len(before.Conflicts) != len(after.Conflicts))) {
			s.isListStale.Store(true)
		}
		step.document.image = *after
		// Without the record, the journal's own copy is of something older.
		step.document.isKept = err == nil && after.hasSomethingToLose()
	}
	s.removeCopies(unusedCopies(steps, before))
	for _, group := range groups {
		s.remember(group)
	}
	if s.journal.IsDueAfresh() {
		if err := s.writeAfresh(); err != nil {
			s.log.Error("the journal couldn't be written afresh", "error", err)
		}
	}
	return nil
}

// unusedCopies are the ones that no document has once steps were taken, given the sources from before.
// Without those, the steps weren't taken, and it's the copies made for them.
func unusedCopies(steps []step, before []*source) []string {
	var unused []string
	for i, step := range steps {
		from := step.draft.source
		if before != nil {
			from = before[i]
		}
		if from != nil && from.copied != nil && from != step.document.image.source {
			unused = append(unused, from.copied.name)
		}
	}
	return unused
}

// writeAfresh needs the keeping lock.
func (s *Store) writeAfresh() error {
	s.mu.Lock()
	documents := make([]*document, 0, len(s.byID))
	for _, document := range s.byID {
		documents = append(documents, document)
	}
	s.mu.Unlock()
	err := s.journal.WriteAfresh(func(add func([]byte) error) error {
		for _, document := range documents {
			if document.image.Version == 0 {
				// It has never been read, so nobody has been told of it.
				continue
			}
			body, err := encode(record{Documents: []savedDocument{document.image.saved(s.small)}})
			if err == nil {
				err = add(body)
			}
			if err != nil {
				return err
			}
		}
		body, err := encode(record{Groups: s.groups})
		if err != nil {
			return err
		}
		return add(body)
	})
	if err != nil {
		return err //nolint:wrapcheck // It says what failed.
	}
	for _, document := range documents {
		document.isKept = document.image.hasSomethingToLose()
	}
	return nil
}
