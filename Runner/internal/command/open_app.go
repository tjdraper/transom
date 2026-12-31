package command

import (
	"context"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

// startedByCommand tells the app that a file is on its way, so it doesn't show the list of projects first.
const startedByCommand = "--started-by-command"

// BundledApp is the Mac app that has this command inside it.
type BundledApp struct {
	path string
}

// FindApp looks for the app around the running command. There's none around the Linux one, or around one
// that was built by itself.
func FindApp() BundledApp {
	command, err := os.Executable()
	if err != nil {
		return BundledApp{}
	}
	// On the PATH, it's a link into the app.
	if command, err = filepath.EvalSymlinks(command); err != nil {
		return BundledApp{}
	}
	return BundledApp{path: appAround(command)}
}

func appAround(command string) string {
	app, isInside := strings.CutSuffix(command, "/Contents/Helpers/transom")
	if !isInside || !strings.HasSuffix(app, ".app") {
		return ""
	}
	return app
}

// Start opens the app.
func (a BundledApp) Start(ctx context.Context) error {
	if a.path == "" {
		return errNoApp
	}
	if err := a.open(ctx, "--args", startedByCommand); err != nil {
		return errors.New("Transom couldn't be opened") //nolint:staticcheck,revive // It starts with the app's name.
	}
	return nil
}

// Show brings the app forward. macOS doesn't let an app do that by itself while someone uses another.
func (a BundledApp) Show(ctx context.Context) {
	if a.path != "" {
		// The file is open by now, and can be reached in the app either way.
		_ = a.open(ctx)
	}
}

func (a BundledApp) open(ctx context.Context, more ...string) error {
	arguments := append([]string{"-a", a.path}, more...)
	return exec.CommandContext(ctx, "/usr/bin/open", arguments...).Run() //nolint:gosec,wrapcheck // G204: it's the app this command is in.
}
