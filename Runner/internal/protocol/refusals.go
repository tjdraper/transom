package protocol

import "encoding/json"

// The refusals below are the ones several requests share. None of a Message holds a path or a name.

// InvalidRequest is for a message that isn't a request.
func InvalidRequest() *Error {
	return &Error{Code: CodeInvalidRequest, Message: "That isn't a request."}
}

// MethodNotFound is for a request the runner doesn't know.
func MethodNotFound() *Error {
	return &Error{Code: CodeMethodNotFound, Message: "There's no such request."}
}

// InvalidParams is for parameters that are missing or wrong.
func InvalidParams() *Error {
	return &Error{Code: CodeInvalidParams, Message: "The parameters aren't right."}
}

// Failed is for the runner's own failure.
func Failed() *Error {
	return &Error{Code: CodeInternalError, Message: "The runner failed."}
}

// Cancelled is for a request its client cancelled.
func Cancelled() *Error {
	return &Error{Code: CodeCancelled, Message: "It was cancelled."}
}

// NotFound is for something that isn't there, whose kind the spec lists.
func NotFound(kind, message string) *Error {
	return withData(CodeNotFound, message, map[string]string{"kind": kind})
}

// Unreadable is for a file or a folder that can't be used, for a reason the spec lists.
func Unreadable(reason, message string) *Error {
	return withData(CodeUnreadable, message, map[string]string{"reason": reason})
}

// NeedsAccess is for a folder macOS guards, with where in System Settings to allow it.
func NeedsAccess(folder, setting, message string) *Error {
	return withData(CodeUnreadable, message, map[string]string{"reason": "needsAccess", "folder": folder, "setting": setting})
}

// AlreadyExists is for a path that something is already at.
func AlreadyExists() *Error {
	return &Error{Code: CodeAlreadyExists, Message: "Something is already there."}
}

// NoTrash is for a computer or a disk with no trash.
func NoTrash() *Error {
	return &Error{Code: CodeNoTrash, Message: "There's no trash for this, so deleting it would be permanent."}
}

// WriteFailed is for a change that couldn't be made, for a reason the spec lists.
func WriteFailed(reason string) *Error {
	return withData(CodeWriteFailed, "The change couldn't be written.", map[string]string{"reason": reason})
}

// OutOfDate is for something that has changed since the version or revision given.
func OutOfDate() *Error {
	return &Error{Code: CodeOutOfDate, Message: "It has changed since."}
}

func withData(code Code, message string, data map[string]string) *Error {
	// Strings always encode.
	body, _ := json.Marshal(data)
	return &Error{Code: code, Message: message, Data: body}
}
