package protocol

import "encoding/json"

// SearchFiles finds files by name.
type SearchFiles struct {
	ProjectID      string `json:"projectId"`
	Query          string `json:"query"`
	Limit          int    `json:"limit"`
	IncludeIgnored bool   `json:"includeIgnored"`
}

// ByteRange is part of a text.
type ByteRange struct {
	Start ByteOffset `json:"start"`
	End   ByteOffset `json:"end"`
}

// FoundPath is a file whose name matches.
type FoundPath struct {
	Path    string      `json:"path"`
	Matched []ByteRange `json:"matched"`
}

// SearchFilesResult has the best match first.
type SearchFilesResult struct {
	Files []FoundPath `json:"files"`
}

// SearchText finds text in a project's files.
type SearchText struct {
	ProjectID      string   `json:"projectId"`
	Query          string   `json:"query"`
	MatchCase      bool     `json:"matchCase"`
	WholeWords     bool     `json:"wholeWords"`
	Regex          bool     `json:"regex"`
	Include        []string `json:"include"`
	Exclude        []string `json:"exclude"`
	IncludeIgnored bool     `json:"includeIgnored"`
	Limit          int      `json:"limit"`
	Replacement    *string  `json:"replacement,omitempty"`
}

// SearchTextResult is what a search came to.
type SearchTextResult struct {
	Files   int  `json:"files"`
	Matches int  `json:"matches"`
	Limited bool `json:"limited"`
}

// TextMatch is one match, with the line it starts on.
type TextMatch struct {
	Start       ByteOffset `json:"start"`
	End         ByteOffset `json:"end"`
	Line        int64      `json:"line"`
	LineStart   ByteOffset `json:"lineStart"`
	Text        string     `json:"text"`
	Replacement *string    `json:"replacement,omitempty"`
}

// FoundText is a file's matches, and the text they were found in.
type FoundText struct {
	Path       string      `json:"path"`
	Revision   string      `json:"revision,omitempty"`
	DocumentID string      `json:"documentId,omitempty"`
	Version    Version     `json:"version,omitempty"`
	Matches    []TextMatch `json:"matches"`
}

// SearchFound has results as they're found. ID is the search request's.
type SearchFound struct {
	ID    int64       `json:"id"`
	Files []FoundText `json:"files"`
}

// Option is one answer to a question.
type Option struct {
	OptionID string `json:"optionId"`
	Label    string `json:"label"`
}

// Question is something only a person can answer.
type Question struct {
	QuestionID string          `json:"questionId"`
	Kind       string          `json:"kind"`
	ProjectID  string          `json:"projectId,omitempty"`
	Title      string          `json:"title"`
	Text       string          `json:"text"`
	About      json.RawMessage `json:"about"`
	Options    []Option        `json:"options"`
}

// AnswerQuestion is a person's answer.
type AnswerQuestion struct {
	QuestionID string `json:"questionId"`
	OptionID   string `json:"optionId"`
	ByPerson   bool   `json:"byPerson"`
}

// IsByPerson reports whether someone chose it.
func (a AnswerQuestion) IsByPerson() bool { return a.ByPerson }

// QuestionID names a question.
type QuestionID struct {
	QuestionID string `json:"questionId"`
}

// OpenRequest asks an app to show a file. Line and Column count from 1, as people write them.
type OpenRequest struct {
	Path        string `json:"path"`
	Line        int64  `json:"line,omitempty"`
	Column      int64  `json:"column,omitempty"`
	WaitForApp  bool   `json:"waitForApp,omitempty"`
	UntilClosed bool   `json:"untilClosed,omitempty"`
}

// OpenRequestResult says that an app took it. RequestID is only there when it's to be told of the file
// being closed.
type OpenRequestResult struct {
	RequestID string `json:"requestId,omitempty"`
}

// OpenRequested offers that to an app.
type OpenRequested struct {
	RequestID   string `json:"requestId"`
	Path        string `json:"path"`
	Line        int64  `json:"line,omitempty"`
	Column      int64  `json:"column,omitempty"`
	UntilClosed bool   `json:"untilClosed,omitempty"`
}

// OpenRequestID names one, for an app that shows the file, or has closed it.
type OpenRequestID struct {
	RequestID string `json:"requestId"`
}

// OpenClosed says that a file was closed, or that the app that showed it is gone.
type OpenClosed struct {
	RequestID string `json:"requestId"`
	Lost      bool   `json:"lost,omitempty"`
}
