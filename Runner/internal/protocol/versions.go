// Package protocol holds the runner's side of the Transom protocol, whose spec is in Protocol/.
package protocol

// Versions is the protocol version a program speaks, and the oldest it still understands.
type Versions struct {
	Version int `json:"version"`
	Oldest  int `json:"oldest"`
}

// Current is what this build speaks.
var Current = Versions{Version: 1, Oldest: 1}

// Agreement is whether an app and a runner can work together, or which one has to be updated.
type Agreement string

// The values are the ones the shared fixtures use.
const (
	Compatible   Agreement = "compatible"
	UpdateApp    Agreement = "updateApp"
	UpdateRunner Agreement = "updateRunner"
)

// Agree compares an app's versions with a runner's.
func Agree(app, runner Versions) Agreement {
	switch {
	case app.Version < runner.Oldest:
		return UpdateApp
	case runner.Version < app.Oldest:
		return UpdateRunner
	default:
		return Compatible
	}
}
