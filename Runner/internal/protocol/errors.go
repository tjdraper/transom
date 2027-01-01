package protocol

import "encoding/json"

// Code says what kind of error an answer holds.
type Code int

// The codes, as §16 of the spec lists them.
const (
	CodeInvalidRequest  Code = -32600
	CodeMethodNotFound  Code = -32601
	CodeInvalidParams   Code = -32602
	CodeInternalError   Code = -32603
	CodeUnauthenticated Code = 1000
	CodeSignInFailed    Code = 1001
	CodeRateLimited     Code = 1002
	CodePairingRefused  Code = 1003
	CodePresenceFailed  Code = 1004
	CodeNeedsPerson     Code = 1005
	CodeLocalOnly       Code = 1006
	CodeNotListening    Code = 1007
	CodeCancelled       Code = 1010
	CodeNotFound        Code = 1011
	CodeAlreadyAnswered Code = 1012
	CodeNoApp           Code = 1013
	CodeUnreadable      Code = 1020
	CodeNotText         Code = 1021
	CodeAlreadyExists   Code = 1022
	CodeNoTrash         Code = 1023
	CodeWriteFailed     Code = 1024
	CodeIsOpen          Code = 1025
	CodeIsScratch       Code = 1026
	CodeOutOfDate       Code = 1030
	CodeVersionGone     Code = 1031
	CodeHasConflicts    Code = 1032
	CodeHasUnsavedEdits Code = 1033
	CodeCannotEncode    Code = 1034
	CodeBadPattern      Code = 1040
)

var codeNames = map[Code]string{
	CodeInvalidRequest:  "invalidRequest",
	CodeMethodNotFound:  "methodNotFound",
	CodeInvalidParams:   "invalidParams",
	CodeInternalError:   "internalError",
	CodeUnauthenticated: "unauthenticated",
	CodeSignInFailed:    "signInFailed",
	CodeRateLimited:     "rateLimited",
	CodePairingRefused:  "pairingRefused",
	CodePresenceFailed:  "presenceFailed",
	CodeNeedsPerson:     "needsPerson",
	CodeLocalOnly:       "localOnly",
	CodeNotListening:    "notListening",
	CodeCancelled:       "cancelled",
	CodeNotFound:        "notFound",
	CodeAlreadyAnswered: "alreadyAnswered",
	CodeNoApp:           "noApp",
	CodeUnreadable:      "unreadable",
	CodeNotText:         "notText",
	CodeAlreadyExists:   "alreadyExists",
	CodeNoTrash:         "noTrash",
	CodeWriteFailed:     "writeFailed",
	CodeIsOpen:          "isOpen",
	CodeIsScratch:       "isScratch",
	CodeOutOfDate:       "outOfDate",
	CodeVersionGone:     "versionGone",
	CodeHasConflicts:    "hasConflicts",
	CodeHasUnsavedEdits: "hasUnsavedEdits",
	CodeCannotEncode:    "cannotEncode",
	CodeBadPattern:      "badPattern",
}

// String is the code's name in the spec, or empty for one this build doesn't know.
func (c Code) String() string {
	return codeNames[c]
}

// Error is a refusal or a failure. Message is safe to log, and Data may not be.
type Error struct {
	Code    Code            `json:"code"`
	Message string          `json:"message"`
	Data    json.RawMessage `json:"data,omitempty"`
}

func (e *Error) Error() string {
	return e.Message
}
