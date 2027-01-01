package protocol

import (
	"encoding/json"
	"fmt"
	"time"
)

// Version numbers a document's texts. Within one document ID, a version always means the same text.
type Version int64

// SentText is a text that can also be null, or left out, which mean different things.
type SentText struct {
	Sent bool
	Text *string
}

// Text is a SentText that holds text.
func Text(text string) SentText {
	return SentText{Sent: true, Text: &text}
}

// IsZero reports whether it's left out.
func (t SentText) IsZero() bool {
	return !t.Sent
}

// MarshalJSON writes the text or null.
func (t SentText) MarshalJSON() ([]byte, error) {
	body, err := json.Marshal(t.Text)
	if err != nil {
		return nil, fmt.Errorf("encoding a text: %w", err)
	}
	return body, nil
}

// UnmarshalJSON notes that the text was sent, even as null.
func (t *SentText) UnmarshalJSON(body []byte) error {
	t.Sent = true
	if err := json.Unmarshal(body, &t.Text); err != nil {
		return fmt.Errorf("decoding a text: %w", err)
	}
	return nil
}

// Source is where a change or a conflict's other text came from.
type Source struct {
	Kind string `json:"kind"`
	Name string `json:"name,omitempty"`
}

// Conflict is lines that two sides changed differently. The document holds one side's text, from
// Start up to End, and Other is the other side's.
type Conflict struct {
	ConflictID string     `json:"conflictId"`
	Start      ByteOffset `json:"start"`
	End        ByteOffset `json:"end"`
	Other      SentText   `json:"other,omitzero"`
	From       Source     `json:"from"`
}

// DocumentState is everything about a document but its text.
type DocumentState struct {
	Path      string     `json:"path"`
	File      string     `json:"file"`
	Writable  bool       `json:"writable"`
	Encoding  string     `json:"encoding"`
	Unsaved   bool       `json:"unsaved"`
	Conflicts []Conflict `json:"conflicts"`
}

// Have is the text a client already shares with the runner.
type Have struct {
	DocumentID string  `json:"documentId"`
	Version    Version `json:"version"`
	Hash       string  `json:"hash,omitempty"`
	// Size is given in place of Hash by a client that no longer has the text itself.
	Size *int64 `json:"size,omitempty"`
}

// OpenDocument follows a file.
type OpenDocument struct {
	Path string `json:"path"`
	Have *Have  `json:"have,omitempty"`
	// Largest is the most bytes the client opens without asking a person, if there's a limit.
	Largest int64 `json:"largest,omitempty"`
}

// OpenDocumentResult has the text's start, or the changes since the text the client has.
type OpenDocumentResult struct {
	DocumentID string        `json:"documentId"`
	Version    Version       `json:"version"`
	Size       int64         `json:"size"`
	Lines      int64         `json:"lines"`
	Text       SentText      `json:"text,omitzero"`
	From       *Version      `json:"from,omitempty"`
	Changes    *[]Change     `json:"changes,omitempty"`
	State      DocumentState `json:"state"`
}

// UnmarshalJSON tells changes of null, which are too many to send, from none being there.
func (r *OpenDocumentResult) UnmarshalJSON(body []byte) error {
	type plain OpenDocumentResult
	if err := json.Unmarshal(body, (*plain)(r)); err != nil {
		return fmt.Errorf("decoding an opened document: %w", err)
	}
	if r.From != nil && r.Changes == nil {
		r.Changes = new([]Change)
	}
	return nil
}

// ReadDocument asks for part of a version's text, or of a conflict's other text.
type ReadDocument struct {
	DocumentID string  `json:"documentId"`
	Version    Version `json:"version,omitempty"`
	ConflictID string  `json:"conflictId,omitempty"`
	// Offset is where to start, unless there's a Line.
	Offset *ByteOffset `json:"offset,omitempty"`
	Line   *int64      `json:"line,omitempty"`
	Length int64       `json:"length"`
}

// ReadDocumentResult is that part.
type ReadDocumentResult struct {
	Offset ByteOffset `json:"offset"`
	Text   string     `json:"text"`
	Size   int64      `json:"size"`
	Line   int64      `json:"line"`
}

// DocumentID names a document.
type DocumentID struct {
	DocumentID string `json:"documentId"`
}

// UploadDocument gives the runner a text it no longer has, in pieces.
type UploadDocument struct {
	DocumentID string     `json:"documentId"`
	UploadID   string     `json:"uploadId,omitempty"`
	Text       string     `json:"text"`
	Done       bool       `json:"done,omitempty"`
	Keep       bool       `json:"keep,omitempty"`
	Unsaved    bool       `json:"unsaved,omitempty"`
	Conflicts  []Conflict `json:"conflicts,omitempty"`
}

// UploadDocumentResult has the upload's ID until its last piece, and then what an edit's answer has.
type UploadDocumentResult struct {
	UploadID string         `json:"uploadId,omitempty"`
	Version  Version        `json:"version,omitempty"`
	State    *DocumentState `json:"state,omitempty"`
	Merged   *Merged        `json:"merged,omitempty"`
}

// EditDocument makes changes to a version's text.
type EditDocument struct {
	DocumentID string   `json:"documentId"`
	Version    Version  `json:"version"`
	EditID     string   `json:"editId"`
	Changes    []Change `json:"changes"`
}

// Merged takes a client from its own text to the merged one. Changes is nil when they're too many
// to send, and the client reads the version instead.
type Merged struct {
	Version Version  `json:"version"`
	Changes []Change `json:"changes"`
}

// EditDocumentResult has the version of the client's own text.
type EditDocumentResult struct {
	Version Version       `json:"version"`
	State   DocumentState `json:"state"`
	Merged  *Merged       `json:"merged,omitempty"`
}

// ResolveConflicts settles conflicts, with the changes that takes.
type ResolveConflicts struct {
	DocumentID  string   `json:"documentId"`
	Version     Version  `json:"version"`
	ConflictIDs []string `json:"conflictIds"`
	Changes     []Change `json:"changes"`
}

// DocumentVersion names one text of a document.
type DocumentVersion struct {
	DocumentID string  `json:"documentId"`
	Version    Version `json:"version"`
}

// DeleteScratch throws away a scratch file, as it is in one version.
type DeleteScratch struct {
	DocumentID string  `json:"documentId"`
	Version    Version `json:"version"`
}

// SetEncoding changes the encoding a file is saved in, or read as.
type SetEncoding struct {
	DocumentID string  `json:"documentId"`
	Version    Version `json:"version"`
	Encoding   string  `json:"encoding"`
	Reread     bool    `json:"reread,omitempty"`
}

// DocumentChanged is a change someone else made. Changes is nil when they're too many to send.
type DocumentChanged struct {
	DocumentID string        `json:"documentId"`
	From       Version       `json:"from"`
	Version    Version       `json:"version"`
	Changes    []Change      `json:"changes"`
	By         Source        `json:"by"`
	State      DocumentState `json:"state"`
}

// SaveDocuments writes documents to their files.
type SaveDocuments struct {
	Documents []DocumentToSave `json:"documents"`
}

// DocumentToSave is one to write. IfPresent keeps a file that was deleted from being made again, for a save
// that no person asked for.
type DocumentToSave struct {
	DocumentVersion
	IfPresent bool `json:"ifPresent,omitempty"`
}

// SaveDocumentAs writes a document to another path, which is its own from then on. Replace is the revision
// of the file there, when a person chose to replace exactly that.
type SaveDocumentAs struct {
	DocumentID string  `json:"documentId"`
	Version    Version `json:"version"`
	Path       string  `json:"path"`
	Replace    string  `json:"replace,omitempty"`
}

// SavedDocument is how saving one document went.
type SavedDocument struct {
	State *DocumentState `json:"state,omitempty"`
	Error *Error         `json:"error,omitempty"`
}

// SaveDocumentsResult has the documents in the order they were given.
type SaveDocumentsResult struct {
	Documents []SavedDocument `json:"documents"`
}

// UnsavedDocument is a file with unsaved edits, open or not.
type UnsavedDocument struct {
	Path       string    `json:"path"`
	DocumentID string    `json:"documentId"`
	Version    Version   `json:"version"`
	Conflicts  int       `json:"conflicts"`
	ChangedAt  time.Time `json:"changedAt"`
	// Scratch is for one that's in no file.
	Scratch bool `json:"scratch,omitempty"`
}

// ListUnsaved asks for a project's files with unsaved edits, or, with no project, those in none.
type ListUnsaved struct {
	ProjectID *string `json:"projectId"`
}

// ListUnsavedResult is those files.
type ListUnsavedResult struct {
	Documents []UnsavedDocument `json:"documents"`
}

// UnsavedDocuments is the same list, sent when it changes.
type UnsavedDocuments struct {
	ProjectID *string           `json:"projectId"`
	Documents []UnsavedDocument `json:"documents"`
}

// FileChanges is what to change in one file, and the text it was made to.
type FileChanges struct {
	Path       string   `json:"path"`
	Revision   string   `json:"revision,omitempty"`
	DocumentID string   `json:"documentId,omitempty"`
	Version    Version  `json:"version,omitempty"`
	Changes    []Change `json:"changes"`
}

// ChangeTogether changes every file or none.
type ChangeTogether struct {
	GroupID string        `json:"groupId"`
	Files   []FileChanges `json:"files"`
	Save    bool          `json:"save"`
}

// GroupID names changes made together.
type GroupID struct {
	GroupID string `json:"groupId"`
}

// ChangedFile is one of the files changed together.
type ChangedFile struct {
	Path       string        `json:"path"`
	DocumentID string        `json:"documentId"`
	Version    Version       `json:"version"`
	State      DocumentState `json:"state"`
	Error      *Error        `json:"error,omitempty"`
}

// ChangeTogetherResult is every file changed.
type ChangeTogetherResult struct {
	Files []ChangedFile `json:"files"`
}
