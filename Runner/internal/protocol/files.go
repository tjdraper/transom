package protocol

import (
	"slices"
	"time"
)

// Project is a folder on the runner's computer. NotWatched is there while it's open and the runner
// can't notice what changes in it.
type Project struct {
	ProjectID string    `json:"projectId"`
	Path      string    `json:"path"`
	Name      string    `json:"name"`
	OpenedAt  time.Time `json:"openedAt"`
	State     string    `json:"state"`

	NotWatched *NotWatched `json:"notWatched,omitempty"`
}

// ProjectList is every project, the most recently opened first.
type ProjectList struct {
	Projects []Project `json:"projects"`
}

// ProjectID names a project.
type ProjectID struct {
	ProjectID string `json:"projectId"`
}

// Path names a file or a folder.
type Path struct {
	Path string `json:"path"`
}

// Paths names several.
type Paths struct {
	Paths []string `json:"paths"`
}

// AddProjectResult is the project added, or the one that was there.
type AddProjectResult struct {
	Project Project `json:"project"`
}

// OpenProjectResult is a project and its files with unsaved edits.
type OpenProjectResult struct {
	Project Project           `json:"project"`
	Unsaved []UnsavedDocument `json:"unsaved"`
}

// KnownFolder is a folder to list, with the revision the client has.
type KnownFolder struct {
	Path     string `json:"path"`
	Revision string `json:"revision,omitempty"`
}

// ListFolders asks what's in folders, and can follow them.
type ListFolders struct {
	Folders []KnownFolder `json:"folders"`
	Follow  bool          `json:"follow,omitempty"`
}

// Entry is one thing in a folder.
type Entry struct {
	Name     string `json:"name"`
	Kind     string `json:"kind"`
	Ignored  bool   `json:"ignored"`
	Link     bool   `json:"link,omitempty"`
	Unusable bool   `json:"unusable,omitempty"`
}

// NotWatched says why a folder can't be followed, or a project can't be watched.
type NotWatched struct {
	Reason  string `json:"reason"`
	Setting string `json:"setting,omitempty"`
}

// Folder is what's in one folder. Entries is left out when it hasn't changed, or can't be listed.
type Folder struct {
	Path       string      `json:"path"`
	Revision   string      `json:"revision,omitempty"`
	Entries    []Entry     `json:"entries,omitzero"`
	Unchanged  bool        `json:"unchanged,omitempty"`
	NotWatched *NotWatched `json:"notWatched,omitempty"`
	Error      *Error      `json:"error,omitempty"`
}

// ListFoldersResult has the folders in the order they were asked for.
type ListFoldersResult struct {
	Folders []Folder `json:"folders"`
}

// Placing is what a request that adds something can say about what's there already, and about undoing it.
type Placing struct {
	// Replace is the revision of what may be replaced, or empty.
	Replace     string `json:"replace,omitempty"`
	Permanently bool   `json:"permanently,omitempty"`
	GroupID     string `json:"groupId,omitempty"`
}

// CreateFile makes a file, a folder, or a link.
type CreateFile struct {
	Placing

	Path   string `json:"path"`
	Kind   string `json:"kind"`
	Target string `json:"target,omitempty"`
}

// DuplicateFile copies a file or a folder.
type DuplicateFile struct {
	FromTo
	Placing
}

// Details are what a client needs to copy one thing. Kind isn't that of what a link leads to.
type Details struct {
	Kind       string     `json:"kind"`
	Revision   string     `json:"revision,omitempty"`
	Size       *int64     `json:"size,omitempty"`
	ModifiedAt *time.Time `json:"modifiedAt,omitempty"`
	Executable bool       `json:"executable,omitempty"`
	Target     string     `json:"target,omitempty"`
}

// NamedDetails are those of one thing in a folder.
type NamedDetails struct {
	Details

	Name     string `json:"name"`
	Unusable bool   `json:"unusable,omitempty"`
	Error    *Error `json:"error,omitempty"`
}

// LookResult is what's at a path, with what's in it when it's a folder.
type LookResult struct {
	Details

	Unsaved bool           `json:"unsaved,omitempty"`
	Entries []NamedDetails `json:"entries,omitzero"`
}

// SendFile is one piece of a file that a client is copying in.
type SendFile struct {
	UploadID string `json:"uploadId"`
	Folder   string `json:"folder"`
	Offset   int64  `json:"offset"`
	Data     []byte `json:"data"`
}

// PutFile puts a file in place whose pieces have all been sent.
type PutFile struct {
	Placing

	UploadID   string     `json:"uploadId"`
	Path       string     `json:"path"`
	Size       int64      `json:"size"`
	ModifiedAt *time.Time `json:"modifiedAt,omitempty"`
	Executable bool       `json:"executable,omitempty"`
}

// UndoAdding takes back everything that was copied with one group ID.
type UndoAdding struct {
	GroupID     string `json:"groupId"`
	Permanently bool   `json:"permanently,omitempty"`
}

// FromTo moves or copies a file.
type FromTo struct {
	From string `json:"from"`
	To   string `json:"to"`
}

// DeleteFiles moves files to the trash, or deletes them for good.
type DeleteFiles struct {
	Paths       []string `json:"paths"`
	Permanently bool     `json:"permanently,omitempty"`
}

// FileOutcome says whether one file was dealt with.
type FileOutcome struct {
	Path  string `json:"path"`
	Error *Error `json:"error,omitempty"`
}

// DeleteFilesResult has the files in the order they were given.
type DeleteFilesResult struct {
	Files []FileOutcome `json:"files"`
}

// ReadFile asks for part of a file's bytes.
type ReadFile struct {
	Path     string `json:"path"`
	Offset   int64  `json:"offset"`
	Length   int64  `json:"length"`
	Revision string `json:"revision,omitempty"`
}

// ReadFileResult is those bytes.
type ReadFileResult struct {
	Data     []byte `json:"data"`
	Size     int64  `json:"size"`
	Revision string `json:"revision"`
}

// CommittedText is a file as the last commit has it.
type CommittedText struct {
	State string  `json:"state"`
	Text  *string `json:"text,omitempty"`
}

// MarkedFolder is a folder the client follows, with the names in it that differ from the last commit.
type MarkedFolder struct {
	Path string `json:"path"`
	// Changed are files that are others there, and folders with one in them.
	Changed []string `json:"changed"`
	// New are files that aren't there, and folders whose only differences are such files.
	New []string `json:"new"`
}

// IsSame reports whether both say the same.
func (f MarkedFolder) IsSame(other MarkedFolder) bool {
	return f.Path == other.Path && slices.Equal(f.Changed, other.Changed) && slices.Equal(f.New, other.New)
}

// Size is about how many bytes it takes in a message.
func (f MarkedFolder) Size() int {
	size := len(f.Path)
	for _, name := range slices.Concat(f.Changed, f.New) {
		size += len(name)
	}
	return size
}

// MarkedFolders are the ones whose marks may be news to the client.
type MarkedFolders struct {
	Folders []MarkedFolder `json:"folders"`
}

// EditorConfigFile is one .editorconfig, which the client parses.
type EditorConfigFile struct {
	Path string `json:"path"`
	Text string `json:"text"`
}

// EditorConfigFiles are those that apply to a file, nearest first.
type EditorConfigFiles struct {
	Files []EditorConfigFile `json:"files"`
}
