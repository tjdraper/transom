package documents

import (
	"context"
	"slices"
	"time"

	"github.com/tjdraper/transom/Runner/internal/merging"
	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// groupsAtMost is how many can be undone.
const groupsAtMost = 20

// group is a change to many files at once.
type group struct {
	ID    string      `json:"id"`
	Files []groupFile `json:"files"`
	// IsSaved is whether the files are saved too.
	IsSaved bool   `json:"isSaved"`
	By      string `json:"by"`
	// IsUndone is set in the same record that puts the files back.
	IsUndone bool `json:"isUndone,omitempty"`
	// Made and Undone are the answers, which a request that's sent again gets too. A group without the
	// one it should have was cut off before all its files were saved.
	Made   *protocol.ChangeTogetherResult `json:"made,omitempty"`
	Undone *protocol.ChangeTogetherResult `json:"undone,omitempty"`
}

type groupFile struct {
	DocumentID string           `json:"documentId"`
	Path       string           `json:"path"`
	Version    protocol.Version `json:"version"`
	// Undo takes Version back to the text before.
	Undo          []protocol.Change `json:"undo"`
	UndoneVersion protocol.Version  `json:"undoneVersion,omitempty"`
}

func (g group) version(i int) protocol.Version {
	if g.IsUndone {
		return g.Files[i].UndoneVersion
	}
	return g.Files[i].Version
}

func (g group) answer() *protocol.ChangeTogetherResult {
	if g.IsUndone {
		return g.Undone
	}
	return g.Made
}

// remember needs the keeping lock.
func (s *Store) remember(g group) {
	known := slices.IndexFunc(s.groups, func(other group) bool { return other.ID == g.ID })
	if known >= 0 {
		// Never the same array, since it may be being read.
		s.groups = slices.Clone(s.groups)
		s.groups[known] = g
		return
	}
	s.groups = append(slices.Clone(s.groups), g)
	if len(s.groups) > groupsAtMost {
		s.groups = s.groups[len(s.groups)-groupsAtMost:]
	}
}

func (s *Store) groupWith(id string) (group, bool) {
	s.keeping.Lock()
	defer s.keeping.Unlock()
	for _, group := range s.groups {
		if group.ID == id {
			return group, true
		}
	}
	return group{}, false
}

// ChangeTogether changes every file, or none.
func (c *Client) ChangeTogether(ctx context.Context, asked protocol.ChangeTogether, answer Answer[protocol.ChangeTogetherResult]) {
	s := c.store
	var none protocol.ChangeTogetherResult
	if asked.GroupID == "" {
		answer(none, protocol.InvalidParams())
		return
	}
	if known, ok := s.groupWith(asked.GroupID); ok {
		c.answerAgain(ctx, known, known.Made, answer)
		return
	}
	documents, refusal := c.findAll(ctx, asked.Files)
	locked := lockAll(documents)
	defer s.tellOfList()
	defer s.releaseAll(locked)
	if refusal != nil {
		answer(none, refusal)
		return
	}
	if len(locked) != len(documents) {
		// One file can't be changed twice in one step.
		answer(none, protocol.InvalidParams())
		return
	}
	var outdated []string
	for i, d := range documents {
		if !s.isAsGiven(ctx, d, asked.Files[i]) {
			outdated = append(outdated, asked.Files[i].Path)
		}
	}
	if len(outdated) > 0 {
		answer(none, protocol.FilesOutOfDate(outdated))
		return
	}
	made := group{ID: asked.GroupID, IsSaved: asked.Save, By: c.name}
	changes := make([][]protocol.Change, len(documents))
	for i, d := range documents {
		if _, err := protocol.Apply(d.image.Text, asked.Files[i].Changes); err != nil {
			answer(none, protocol.InvalidParams())
			return
		}
		changes[i] = asked.Files[i].Changes
		made.Files = append(made.Files, groupFile{
			DocumentID: d.image.ID, Path: d.image.Path, Version: d.image.Highest + 1, Undo: inverse(d.image.Text, changes[i]),
		})
	}
	s.changeAll(ctx, made, documents, changes, answer)
}

// findAll finds the documents of files that are to change, and gives the ones it found even when
// others are refused.
func (c *Client) findAll(ctx context.Context, asked []protocol.FileChanges) ([]*document, *protocol.Error) {
	var documents []*document
	for _, file := range asked {
		var d *document
		var refusal *protocol.Error
		isThere := true
		if file.DocumentID != "" {
			d, _, refusal = c.take(file.DocumentID)
		} else {
			d, isThere, refusal = c.store.open(ctx, file.Path)
		}
		if refusal != nil {
			if refusal.Code == protocol.CodeNotFound {
				refusal = protocol.FilesOutOfDate([]string{file.Path})
			}
			return documents, refusal
		}
		if !isThere {
			c.store.release(d)
			return documents, protocol.FilesOutOfDate([]string{file.Path})
		}
		documents = append(documents, d)
		d.mu.Unlock()
	}
	return documents, nil
}

func (s *Store) isAsGiven(ctx context.Context, d *document, asked protocol.FileChanges) bool {
	if d.isForgotten || s.refresh(ctx, d) != nil || !d.image.HasText || len(d.image.Conflicts) > 0 {
		return false
	}
	if asked.DocumentID != "" {
		return asked.Version == d.image.Version
	}
	// Someone may have typed in it since it was searched.
	return !d.image.IsMissing && asked.Revision == RevisionOf(d.image.Revision, d.image.FileEncoding) && !d.image.isUnsaved()
}

// changeAll makes the changes in one record, saves the files if they're to be, and answers. It needs
// every document's lock, and they're all up to date.
func (s *Store) changeAll(
	ctx context.Context, g group, documents []*document, changes [][]protocol.Change, answer Answer[protocol.ChangeTogetherResult],
) {
	var none protocol.ChangeTogetherResult
	by := protocol.Source{Kind: "command", Name: g.By}
	steps := make([]step, len(documents))
	before := make([]protocol.Version, len(documents))
	for i, d := range documents {
		next := d.image.draft()
		if next.advance(g.version(i), changes[i], by) != nil {
			answer(none, protocol.Failed())
			return
		}
		next.ChangedAt = time.Now().UTC()
		steps[i], before[i] = step{document: d, draft: next}, d.image.Version
	}
	if err := s.commit(steps, nil, g); err != nil {
		answer(none, s.access.WriteRefusal(s.folder, err))
		return
	}
	refusals := make([]*protocol.Error, len(documents))
	if g.IsSaved {
		isInPlace := s.inPlace(ctx)
		for i, d := range documents {
			refusals[i] = s.saveQuietly(ctx, d, isInPlace)
		}
	}
	result := s.settle(g, documents, refusals)
	answer(*result, nil)
	for i, d := range documents {
		told := changes[i]
		if d.image.Version != g.version(i) {
			// Saving found that another program had changed the file.
			text, _ := d.image.at(before[i])
			told = merging.Changes(text, d.image.Text)
		}
		d.tell(nil, before[i], told, by)
	}
}

// saveQuietly saves a document whose followers hear of it later, with the change itself.
func (s *Store) saveQuietly(ctx context.Context, d *document, isInPlace func(string) bool) *protocol.Error {
	followers := d.followers
	d.followers = nil
	defer func() { d.followers = followers }()
	return s.save(ctx, d, isInPlace, protocol.Source{Kind: "command"}, nil)
}

// settle keeps a group's answer, for a request that's sent again. It needs every document's lock.
func (s *Store) settle(g group, documents []*document, refusals []*protocol.Error) *protocol.ChangeTogetherResult {
	result := &protocol.ChangeTogetherResult{Files: []protocol.ChangedFile{}}
	room := roomInMessage()
	for i, d := range documents {
		result.Files = append(result.Files, protocol.ChangedFile{
			Path: g.Files[i].Path, DocumentID: g.Files[i].DocumentID, Version: g.version(i), State: d.state(nil, room), Error: refusals[i],
		})
	}
	if g.IsUndone {
		g.Undone = result
	} else {
		g.Made = result
	}
	if err := s.commit(nil, nil, g); err != nil {
		s.log.Warn("the answer to a change of many files couldn't be kept")
	}
	return result
}

// UndoTogether puts every file of a group back, or none.
func (c *Client) UndoTogether(ctx context.Context, id string, answer Answer[protocol.ChangeTogetherResult]) {
	s := c.store
	var none protocol.ChangeTogetherResult
	g, ok := s.groupWith(id)
	if !ok {
		answer(none, protocol.NotFound("group", "The runner no longer has those changes."))
		return
	}
	if g.IsUndone {
		c.answerAgain(ctx, g, g.Undone, answer)
		return
	}
	documents, isWhole := s.documentsOf(g)
	locked := lockAll(documents)
	defer s.tellOfList()
	defer s.releaseAll(locked)
	outdated := []string{}
	for i, d := range documents {
		if d == nil || d.isForgotten || s.refresh(ctx, d) != nil || !d.image.HasText || len(d.image.Conflicts) > 0 ||
			d.image.IsMissing || d.image.Version != g.Files[i].Version {
			outdated = append(outdated, g.Files[i].Path)
		}
	}
	if !isWhole || len(outdated) > 0 {
		answer(none, protocol.FilesOutOfDate(outdated))
		return
	}
	g.IsUndone, g.By = true, c.name
	g.Files = slices.Clone(g.Files)
	changes := make([][]protocol.Change, len(documents))
	for i, d := range documents {
		g.Files[i].UndoneVersion = d.image.Highest + 1
		changes[i] = g.Files[i].Undo
	}
	s.changeAll(ctx, g, documents, changes, answer)
}

// documentsOf are a group's, and whether the runner still knows all of them.
func (s *Store) documentsOf(g group) (documents []*document, isWhole bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, file := range g.Files {
		d := s.byID[file.DocumentID]
		if d == nil {
			return nil, false
		}
		documents = append(documents, d)
	}
	return documents, true
}

func (c *Client) answerAgain(ctx context.Context, g group, known *protocol.ChangeTogetherResult, answer Answer[protocol.ChangeTogetherResult]) {
	if known == nil {
		known = c.store.resumeGroup(ctx, g)
	}
	if known == nil {
		answer(protocol.ChangeTogetherResult{}, protocol.Failed())
		return
	}
	answer(*known, nil)
}

// resumeGroups saves the files of groups that were cut off. Whoever asked for them asked for that.
func (s *Store) resumeGroups(ctx context.Context) {
	s.keeping.Lock()
	groups := s.groups
	s.keeping.Unlock()
	for _, g := range groups {
		if g.answer() == nil {
			s.log.Info("finishing a change of many files that was cut off", "files", len(g.Files))
			s.resumeGroup(ctx, g)
		}
	}
}

func (s *Store) resumeGroup(ctx context.Context, g group) *protocol.ChangeTogetherResult {
	documents, isWhole := s.documentsOf(g)
	if !isWhole {
		return nil
	}
	locked := lockAll(documents)
	defer s.releaseAll(locked)
	// Another request can have got here first.
	if now, ok := s.groupWith(g.ID); ok && now.IsUndone == g.IsUndone && now.answer() != nil {
		return now.answer()
	}
	refusals := make([]*protocol.Error, len(documents))
	isInPlace := s.inPlace(ctx)
	for i, d := range documents {
		if refusals[i] = s.refresh(ctx, d); refusals[i] != nil || !g.IsSaved {
			continue
		}
		switch {
		case d.image.Version != g.version(i):
			refusals[i] = protocol.OutOfDate()
		case len(d.image.Conflicts) > 0:
			refusals[i] = protocol.HasConflicts()
		case d.image.HasText:
			refusals[i] = s.save(ctx, d, isInPlace, protocol.Source{Kind: "command"}, nil)
		}
	}
	return s.settle(g, documents, refusals)
}
