package protocol

import (
	"encoding/json"
	"math"
	"time"
)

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

// Unauthenticated is for a connection that has to sign in first.
func Unauthenticated() *Error {
	return &Error{Code: CodeUnauthenticated, Message: "This connection hasn't signed in."}
}

// SignInFailed doesn't say why, which would tell a stranger which devices are paired.
func SignInFailed() *Error {
	return &Error{Code: CodeSignInFailed, Message: "Signing in failed."}
}

// RateLimited is for too many failures, with how long to wait.
func RateLimited(wait time.Duration) *Error {
	seconds := int(math.Ceil(wait.Seconds()))
	return withData(CodeRateLimited, "There have been too many failures. Try again later.", map[string]int{"retryAfter": seconds})
}

// PairingRefused doesn't say why, for the same reason as SignInFailed.
func PairingRefused() *Error {
	return &Error{Code: CodePairingRefused, Message: "Pairing was refused."}
}

// PresenceFailed is for a proof that a person is there which isn't one.
func PresenceFailed() *Error {
	return &Error{Code: CodePresenceFailed, Message: "That didn't prove a person is here."}
}

// NoPairingPassword is for an account that needs a pairing password, and has none yet.
func NoPairingPassword() *Error {
	return NotFound("pairingPassword", "This computer has no pairing password.")
}

// NeedsPerson is for what only a person can choose.
func NeedsPerson() *Error {
	return &Error{Code: CodeNeedsPerson, Message: "A person has to choose this."}
}

// LocalOnly is for what works only on the Unix socket.
func LocalOnly() *Error {
	return &Error{Code: CodeLocalOnly, Message: "This works only on the runner's own computer."}
}

// NotListening is for pairing while no device could reach the runner.
func NotListening() *Error {
	return &Error{Code: CodeNotListening, Message: "The runner has no address a device could reach."}
}

// Cancelled is for a request its client cancelled.
func Cancelled() *Error {
	return &Error{Code: CodeCancelled, Message: "It was cancelled."}
}

// NotFound is for something that isn't there, whose kind the spec lists.
func NotFound(kind, message string) *Error {
	return withData(CodeNotFound, message, map[string]string{"kind": kind})
}

// AlreadyAnswered is for a question that someone else answered first.
func AlreadyAnswered() *Error {
	return &Error{Code: CodeAlreadyAnswered, Message: "Another device answered first."}
}

// NoApp is for a file that no app has said it will show.
func NoApp() *Error {
	return &Error{Code: CodeNoApp, Message: "No app is connected."}
}

// Unreadable is for a file or a folder that can't be used, for a reason the spec lists.
func Unreadable(reason, message string) *Error {
	return withData(CodeUnreadable, message, map[string]string{"reason": reason})
}

// TooLarge is for a file that would take more memory than its runner's computer can spare.
func TooLarge(size, largest int64) *Error {
	return withData(CodeUnreadable, "The file is too large to open.", map[string]any{"reason": "tooLarge", "size": size, "largest": largest})
}

// OverLargest is for a file that's larger than the client said it would open.
func OverLargest(size int64) *Error {
	return withData(CodeUnreadable, "The file is larger than was asked for.", map[string]any{"reason": "overLargest", "size": size})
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

// IsOpen is for a file that can't be replaced while its own document may be needed.
func IsOpen() *Error {
	return &Error{Code: CodeIsOpen, Message: "That file is open, or has unsaved edits."}
}

// IsScratch is for saving a document that's in no file.
func IsScratch() *Error {
	return &Error{Code: CodeIsScratch, Message: "A scratch file has to be saved as a file first."}
}

// OutOfDate is for something that has changed since the version or revision given.
func OutOfDate() *Error {
	return &Error{Code: CodeOutOfDate, Message: "It has changed since."}
}

// FilesOutOfDate is for changes to many files, of which some have changed since.
func FilesOutOfDate(paths []string) *Error {
	return withData(CodeOutOfDate, "Some files have changed.", map[string][]string{"paths": paths})
}

// VersionGone is for a version of a document that the runner no longer has.
func VersionGone() *Error {
	return &Error{Code: CodeVersionGone, Message: "The runner no longer has that version."}
}

// HasConflicts is for a document that can't be saved until its conflicts are settled.
func HasConflicts() *Error {
	return &Error{Code: CodeHasConflicts, Message: "A conflict has to be settled first."}
}

// HasUnsavedEdits is for something that would lose unsaved edits.
func HasUnsavedEdits() *Error {
	return &Error{Code: CodeHasUnsavedEdits, Message: "There are unsaved edits, which this would lose."}
}

// NotText is for a file that isn't text the runner can write back exactly.
func NotText() *Error {
	return &Error{Code: CodeNotText, Message: "The file isn't text."}
}

// CannotEncode is for text that the file's encoding can't hold, from offset on.
func CannotEncode(offset int64) *Error {
	return withData(CodeCannotEncode, "The file's encoding can't hold this text.", map[string]int64{"offset": offset})
}

func withData[Value any](code Code, message string, data map[string]Value) *Error {
	// Strings and numbers always encode.
	body, _ := json.Marshal(data)
	return &Error{Code: code, Message: message, Data: body}
}
