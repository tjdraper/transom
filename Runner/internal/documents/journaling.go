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

	Whole      *texts      `json:"whole,omitempty"`
	Operations []operation `json:"operations,omitempty"`
	IsAtRest   bool        `json:"isAtRest,omitempty"`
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

func (i image) saved() savedDocument {
	if !i.hasSomethingToLose() {
		return savedDocument{details: i.atRest().details, IsAtRest: true}
	}
	return savedDocument{details: i.details, Whole: &i.texts}
}

func (d *draft) saved(before *document) savedDocument {
	if d.isWhole || !before.isKept || !d.hasSomethingToLose() {
		return d.image.saved()
	}
	next := savedDocument{details: d.details, Operations: d.operations}
	next.Conflicts = slices.Clone(d.Conflicts)
	for i := range next.Conflicts {
		isKnown := slices.ContainsFunc(before.image.Conflicts, func(c conflict) bool { return c.ID == next.Conflicts[i].ID })
		if isKnown {
			next.Conflicts[i].Other = nil
		}
	}
	return next
}

// restored is the image that a record leaves a document with.
func restored(before image, next savedDocument) (image, error) {
	switch {
	case next.IsAtRest:
		return image{details: next.details}, nil
	case next.Whole != nil:
		return image{details: next.details, texts: *next.Whole}, nil
	}
	after := image{details: before.details, texts: before.texts}
	for _, operation := range next.Operations {
		if err := after.do(&after.details, operation); err != nil {
			return image{}, err
		}
	}
	after.details = next.details
	after.Conflicts = slices.Clone(next.Conflicts)
	for i := range after.Conflicts {
		if after.Conflicts[i].Other != nil {
			continue
		}
		known := slices.IndexFunc(before.Conflicts, func(c conflict) bool { return c.ID == after.Conflicts[i].ID })
		if known < 0 {
			return image{}, errors.New("a conflict's other text is nowhere in the journal")
		}
		after.Conflicts[i].Other = before.Conflicts[known].Other
	}
	return after, nil
}

// take does what a record says, while the journal is read.
func (s *Store) take(body []byte) error {
	var next record
	if err := json.Unmarshal(body, &next); err != nil {
		return fmt.Errorf("decoding a record: %w", err)
	}
	images := make([]image, len(next.Documents))
	for i, document := range next.Documents {
		var before image
		if known := s.byID[document.ID]; known != nil {
			before = known.image
		}
		var err error
		if images[i], err = restored(before, document); err != nil {
			return err
		}
	}
	for _, id := range next.Forgotten {
		delete(s.byID, id)
	}
	for _, image := range images {
		known := s.byID[image.ID]
		if known == nil {
			known = newDocument(image)
			s.byID[image.ID] = known
		}
		known.image, known.isKept = image, image.hasSomethingToLose()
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
	s.keeping.Lock()
	defer s.keeping.Unlock()
	next := record{Forgotten: forgotten, Groups: groups}
	isPrecious := len(groups) > 0
	for _, step := range steps {
		next.Documents = append(next.Documents, step.draft.saved(step.document))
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
			return err
		}
	}
	for _, step := range steps {
		before, after := &step.document.image, &step.draft.image
		if isListed(before) != isListed(after) || (isListed(after) && (before.Path != after.Path || len(before.Conflicts) != len(after.Conflicts))) {
			s.isListStale.Store(true)
		}
		step.document.image = *after
		// Without the record, the journal's own copy is of something older.
		step.document.isKept = err == nil && after.hasSomethingToLose()
	}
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
			body, err := encode(record{Documents: []savedDocument{document.image.saved()}})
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
