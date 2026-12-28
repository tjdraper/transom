// Package service runs the runner in the background as its user's service, and installs it on Linux.
// On the Mac, the app registers it.
package service

import (
	"context"
	"fmt"
	"log/slog"
	"os"
	"strings"
	"time"

	"github.com/tjdraper/transom/Runner/internal/connections"
	"github.com/tjdraper/transom/Runner/internal/folders"
	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// Options are what Run needs.
type Options struct {
	DataFolder string
	Version    string
	Log        *slog.Logger
}

// Run is the runner, until ctx is cancelled. It refuses to start while another one is using the same
// data folder. None of its errors holds a path.
func Run(ctx context.Context, options Options) error {
	started := time.Now()
	home, err := os.UserHomeDir()
	if err != nil {
		return fmt.Errorf("finding the home folder: %w", err)
	}
	if err := os.MkdirAll(options.DataFolder, 0o700); err != nil {
		return fmt.Errorf("making the data folder: %w", withoutPath(err))
	}
	// MkdirAll leaves the mode of a folder that's already there alone.
	if err := os.Chmod(options.DataFolder, 0o700); err != nil { //nolint:gosec // G302: a folder can't be opened without its search bit.
		return fmt.Errorf("restricting the data folder: %w", withoutPath(err))
	}
	lock, err := lockFolder(options.DataFolder)
	if err != nil {
		return err
	}
	defer func() { _ = lock.Close() }()

	// Closing it removes the socket too.
	listener, err := connections.Listen(ctx, SocketPath(options.DataFolder))
	if err != nil {
		return err //nolint:wrapcheck // It says what failed.
	}
	defer func() { _ = listener.Close() }()

	server := connections.NewServer(connections.Options{
		Runner:   protocol.RunnerInfo{Name: computerName(), Version: options.Version, Platform: Platform},
		Home:     home,
		Presence: presence,
		Folders:  folders.NewLister(home),
		Log:      options.Log,
	})
	options.Log.Info("the runner started", "version", options.Version, "took", time.Since(started).Round(time.Millisecond))
	err = server.Serve(ctx, listener)
	options.Log.Info("the runner stopped", "after", time.Since(started).Round(time.Second))
	return err //nolint:wrapcheck // It says what failed.
}

// computerName leaves out the domain, which a Mac adds to its name, as in Desk.local.
func computerName() string {
	name, err := os.Hostname()
	if err != nil {
		return "This computer"
	}
	name, _, _ = strings.Cut(name, ".")
	return name
}
