package connections

import (
	"context"
	"path/filepath"
	"slices"
	"sync"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

// aboutDocuments is a request that answers for itself, so that its answer goes out in the order things
// happened to the document, or to a file that's being sent.
type aboutDocuments struct {
	// names are what tells that two requests are about the same document.
	names  func(params any) []string
	handle func(ctx context.Context, client *connection, params any, answer func(any, *protocol.Error))
}

var documentHandlers = map[string]aboutDocuments{
	"document/open": about(func(p *protocol.OpenDocument) []string {
		names := []string{filepath.Clean(p.Path)}
		if p.Have != nil {
			names = append(names, p.Have.DocumentID)
		}
		return names
	}, func(ctx context.Context, c *connection, p *protocol.OpenDocument, answer func(protocol.OpenDocumentResult, *protocol.Error)) {
		c.documents.Open(ctx, *p, answer)
	}),
	"document/read": about(func(p *protocol.ReadDocument) []string { return []string{p.DocumentID} },
		func(_ context.Context, c *connection, p *protocol.ReadDocument, answer func(protocol.ReadDocumentResult, *protocol.Error)) {
			answer(c.documents.Read(*p))
		}),
	"document/close": about(func(p *protocol.DocumentID) []string { return []string{p.DocumentID} },
		func(_ context.Context, c *connection, p *protocol.DocumentID, answer func(protocol.Empty, *protocol.Error)) {
			c.documents.Close(p.DocumentID, answer)
		}),
	"document/upload": about(func(p *protocol.UploadDocument) []string { return []string{p.DocumentID} },
		func(_ context.Context, c *connection, p *protocol.UploadDocument, answer func(protocol.UploadDocumentResult, *protocol.Error)) {
			c.documents.Upload(*p, answer)
		}),
	"document/edit": about(func(p *protocol.EditDocument) []string { return []string{p.DocumentID} },
		func(_ context.Context, c *connection, p *protocol.EditDocument, answer func(protocol.EditDocumentResult, *protocol.Error)) {
			c.documents.Edit(*p, answer)
		}),
	"document/resolve": about(func(p *protocol.ResolveConflicts) []string { return []string{p.DocumentID} },
		func(ctx context.Context, c *connection, p *protocol.ResolveConflicts, answer func(protocol.EditDocumentResult, *protocol.Error)) {
			c.documents.Resolve(context.WithoutCancel(ctx), *p, answer)
		}),
	"document/revert": about(func(p *protocol.DocumentVersion) []string { return []string{p.DocumentID} },
		func(ctx context.Context, c *connection, p *protocol.DocumentVersion, answer func(protocol.EditDocumentResult, *protocol.Error)) {
			c.documents.Revert(context.WithoutCancel(ctx), *p, answer)
		}),
	"document/setEncoding": about(func(p *protocol.SetEncoding) []string { return []string{p.DocumentID} },
		func(ctx context.Context, c *connection, p *protocol.SetEncoding, answer func(protocol.EditDocumentResult, *protocol.Error)) {
			c.documents.SetEncoding(context.WithoutCancel(ctx), *p, answer)
		}),
	"document/saveAs": about(func(p *protocol.SaveDocumentAs) []string { return []string{p.DocumentID, filepath.Clean(p.Path)} },
		func(ctx context.Context, c *connection, p *protocol.SaveDocumentAs, answer func(protocol.Empty, *protocol.Error)) {
			c.documents.SaveAs(context.WithoutCancel(ctx), *p, answer)
		}),
	"documents/save": about(func(p *protocol.SaveDocuments) []string {
		var names []string
		for _, document := range p.Documents {
			names = append(names, document.DocumentID)
		}
		return names
	}, func(ctx context.Context, c *connection, p *protocol.SaveDocuments, answer func(protocol.SaveDocumentsResult, *protocol.Error)) {
		c.documents.Save(context.WithoutCancel(ctx), *p, answer)
	}),
	"documents/changeTogether": about(func(p *protocol.ChangeTogether) []string {
		names := []string{p.GroupID}
		for _, file := range p.Files {
			names = append(names, filepath.Clean(file.Path), file.DocumentID)
		}
		return names
	}, func(ctx context.Context, c *connection, p *protocol.ChangeTogether, answer func(protocol.ChangeTogetherResult, *protocol.Error)) {
		c.documents.ChangeTogether(context.WithoutCancel(ctx), *p, answer)
	}),
	"documents/undoTogether": about(func(p *protocol.GroupID) []string { return []string{p.GroupID} },
		func(ctx context.Context, c *connection, p *protocol.GroupID, answer func(protocol.ChangeTogetherResult, *protocol.Error)) {
			c.documents.UndoTogether(context.WithoutCancel(ctx), p.GroupID, answer)
		}),
	"documents/makeScratch": about(func(*protocol.Empty) []string { return nil },
		func(ctx context.Context, c *connection, _ *protocol.Empty, answer func(protocol.Path, *protocol.Error)) {
			c.documents.MakeScratch(context.WithoutCancel(ctx), answer)
		}),
	"documents/deleteScratch": about(func(p *protocol.DeleteScratch) []string { return []string{p.DocumentID} },
		func(_ context.Context, c *connection, p *protocol.DeleteScratch, answer func(protocol.Empty, *protocol.Error)) {
			c.documents.DeleteScratch(*p, answer)
		}),
	"documents/listUnsaved": about(func(*protocol.ListUnsaved) []string { return nil }, listUnsaved),
	"files/send": about(func(p *protocol.SendFile) []string { return []string{p.UploadID} },
		func(ctx context.Context, c *connection, p *protocol.SendFile, answer func(protocol.Empty, *protocol.Error)) {
			answer(protocol.Empty{}, c.uploads.Send(context.WithoutCancel(ctx), *p))
		}),
	"files/put": about(func(p *protocol.PutFile) []string { return []string{p.UploadID} },
		func(ctx context.Context, c *connection, p *protocol.PutFile, answer func(protocol.Empty, *protocol.Error)) {
			answer(protocol.Empty{}, c.uploads.Put(context.WithoutCancel(ctx), *p))
		}),
	"files/move": about(func(p *protocol.FromTo) []string { return []string{filepath.Clean(p.From), filepath.Clean(p.To)} },
		func(ctx context.Context, c *connection, p *protocol.FromTo, answer func(protocol.Empty, *protocol.Error)) {
			ctx = context.WithoutCancel(ctx)
			c.documents.Move(ctx, *p, func() *protocol.Error { return c.server.Files.Move(ctx, *p) }, answer)
		}),
}

func about[Params, Result any](
	names func(*Params) []string,
	handle func(context.Context, *connection, *Params, func(Result, *protocol.Error)),
) aboutDocuments {
	return aboutDocuments{
		names: func(params any) []string {
			typed, ok := params.(*Params)
			if !ok {
				return nil
			}
			return slices.DeleteFunc(names(typed), func(name string) bool { return name == "" })
		},
		handle: func(ctx context.Context, client *connection, params any, answer func(any, *protocol.Error)) {
			typed, ok := params.(*Params)
			if !ok {
				answer(nil, protocol.Failed())
				return
			}
			handle(ctx, client, typed, func(result Result, refusal *protocol.Error) { answer(result, refusal) })
		},
	}
}

func listUnsaved(
	_ context.Context, client *connection, asked *protocol.ListUnsaved, answer func(protocol.ListUnsavedResult, *protocol.Error),
) {
	var folder *string
	if asked.ProjectID != nil {
		found, refusal := client.server.Projects.Folder(*asked.ProjectID)
		if refusal != nil {
			answer(protocol.ListUnsavedResult{}, refusal)
			return
		}
		folder = &found
	}
	answer(protocol.ListUnsavedResult{Documents: client.server.unsavedIn(folder)}, nil)
}

// unsavedIn lists the files with unsaved edits in a project's folder, or, without one, those in no
// project and every scratch file.
func (s *Server) unsavedIn(folder *string) []protocol.UnsavedDocument {
	if folder != nil {
		return s.Documents.Unsaved(func(path string) bool { return watching.IsWithin(*folder, path) })
	}
	folders := s.Projects.Folders()
	return s.Documents.UnsavedAndScratch(func(path string) bool {
		return !slices.ContainsFunc(folders, func(folder string) bool { return watching.IsWithin(folder, path) })
	})
}

// unsavedTold is the lists a client was last told, by their projects. The files in no project go by an
// empty ID.
type unsavedTold struct {
	mu    sync.Mutex
	lists map[string][]protocol.UnsavedDocument
	// answering is how many of the client's requests about documents have no answer yet. The lists wait
	// for them, since an answer comes before what its request causes. isDue is whether one is waiting.
	answering int
	isDue     bool
}

func (u *unsavedTold) begin() {
	u.mu.Lock()
	defer u.mu.Unlock()
	u.answering++
}

// end reports whether the lists have waited for this.
func (u *unsavedTold) end() bool {
	u.mu.Lock()
	defer u.mu.Unlock()
	u.answering--
	if u.answering > 0 || !u.isDue {
		return false
	}
	u.isDue = false
	return true
}

// isWaiting has the lists told later if they have to wait.
func (u *unsavedTold) isWaiting() bool {
	u.mu.Lock()
	defer u.mu.Unlock()
	u.isDue = u.answering > 0
	return u.isDue
}

func (u *unsavedTold) remember(id string, list []protocol.UnsavedDocument) (isNews bool) {
	u.mu.Lock()
	defer u.mu.Unlock()
	if u.lists == nil {
		u.lists = map[string][]protocol.UnsavedDocument{}
	}
	// Versions aren't sent as they change.
	isNews = !slices.EqualFunc(u.lists[id], list, func(a, b protocol.UnsavedDocument) bool {
		return a.Path == b.Path && a.DocumentID == b.DocumentID && a.Conflicts == b.Conflicts
	})
	u.lists[id] = list
	return isNews
}

// announceUnsaved tells every client the lists it's concerned with, if they're others than it was told.
func (s *Server) announceUnsaved() {
	s.mu.Lock()
	clients := make([]*connection, 0, len(s.open))
	for client := range s.open {
		if client.signedIn.Load() {
			clients = append(clients, client)
		}
	}
	s.mu.Unlock()
	for _, client := range clients {
		client.tellUnsaved()
	}
}

func (c *connection) tellUnsaved() {
	if c.unsaved.isWaiting() {
		return
	}
	c.server.telling.Lock()
	defer c.server.telling.Unlock()
	for id, folder := range c.watching.openFolders() {
		if list := c.server.unsavedIn(&folder); c.unsaved.remember(id, list) {
			c.notify("documents/unsaved", protocol.UnsavedDocuments{ProjectID: &id, Documents: list})
		}
	}
	if list := c.server.unsavedIn(nil); c.unsaved.remember("", list) {
		c.notify("documents/unsaved", protocol.UnsavedDocuments{Documents: list})
	}
}
