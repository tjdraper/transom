// Package service runs the runner in the background as its user's service, and installs it on Linux.
// On the Mac, the app registers it.
package service

import (
	"context"
	"fmt"
	"log/slog"
	"net"
	"os"
	"strings"
	"sync"
	"time"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/comparing"
	"github.com/tjdraper/transom/Runner/internal/connections"
	"github.com/tjdraper/transom/Runner/internal/devices"
	"github.com/tjdraper/transom/Runner/internal/documents"
	"github.com/tjdraper/transom/Runner/internal/editorconfig"
	"github.com/tjdraper/transom/Runner/internal/files"
	"github.com/tjdraper/transom/Runner/internal/finding"
	"github.com/tjdraper/transom/Runner/internal/folders"
	"github.com/tjdraper/transom/Runner/internal/identity"
	"github.com/tjdraper/transom/Runner/internal/ignoring"
	"github.com/tjdraper/transom/Runner/internal/lastcommit"
	"github.com/tjdraper/transom/Runner/internal/listening"
	"github.com/tjdraper/transom/Runner/internal/memory"
	"github.com/tjdraper/transom/Runner/internal/opening"
	"github.com/tjdraper/transom/Runner/internal/presence"
	"github.com/tjdraper/transom/Runner/internal/projects"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/questions"
	"github.com/tjdraper/transom/Runner/internal/repositories"
	"github.com/tjdraper/transom/Runner/internal/saving"
	"github.com/tjdraper/transom/Runner/internal/secrets"
	"github.com/tjdraper/transom/Runner/internal/textsearch"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

// Options are what Run needs.
type Options struct {
	DataFolder string
	Version    string
	Log        *slog.Logger
	// Secrets is where the runner's own key is.
	Secrets secrets.Store
	// presence is the system's own, except in tests, which have nobody to ask.
	presence connections.Presence
	// serving is given the Unix socket's listener, in tests that break it.
	serving func(net.Listener)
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

	reached := access.New(home)
	watcher := watching.New()
	kept, err := projects.Load(projects.Options{DataFolder: options.DataFolder, Access: reached, Watcher: watcher, Log: options.Log})
	if err != nil {
		return err //nolint:wrapcheck // It says what failed.
	}
	open, err := documents.Load(documents.Options{
		DataFolder: options.DataFolder, Access: reached, Watcher: watcher, Log: options.Log, Name: ComputerName(),
		ContainerSockets: saving.ContainerSockets(home), Memory: memory.Total(),
	})
	if err != nil {
		return err //nolint:wrapcheck // It says what failed.
	}
	defer func() { _ = open.Close() }()
	var resuming sync.WaitGroup
	resuming.Go(func() { open.Resume(ctx) })
	written := files.New(files.Options{Access: reached, Log: options.Log, DataFolder: options.DataFolder, WithoutEdits: open.WithoutEdits})
	resuming.Go(func() { written.Resume(ctx) })
	defer resuming.Wait()
	user := repositories.NewUser(reached)
	rules := &ignoring.Finder{User: user, Projects: kept.Folders}
	kept.UseRules(rules)

	paired, err := devices.Load(options.DataFolder, options.Log)
	if err != nil {
		return err //nolint:wrapcheck // It says what failed.
	}
	if options.presence == nil {
		options.presence = presence.New(options.DataFolder, options.Log)
	}
	var server *connections.Server
	network, err := listening.Load(listening.Options{
		DataFolder: options.DataFolder, Log: options.Log, Serve: func(conn net.Conn) { server.ServeNetwork(conn) },
	})
	if err != nil {
		return err //nolint:wrapcheck // It says what failed.
	}
	server, err = connections.NewServer(connections.Options{
		Runner:   protocol.RunnerInfo{Name: ComputerName(), Version: options.Version, Platform: Platform},
		Home:     home,
		Presence: options.presence,
		Network:  network,
		Devices:  paired,
		Projects: kept,
		Folders:  folders.NewLister(reached, rules),
		Files:    written,
		Commits:  &lastcommit.Reader{Access: reached, User: user, Rules: rules},
		Comparer: &comparing.Comparer{Access: reached, User: user, Rules: rules, Watcher: watcher, Log: options.Log},
		Watcher:  watcher,
		Log:      options.Log,

		EditorConfig: &editorconfig.Reader{Access: reached},

		Documents: open,
		Names:     finding.New(reached, rules, options.Log),
		Texts:     &textsearch.Searcher{Access: reached, Rules: rules, Documents: open},
		Questions: questions.NewBoard(options.Log),
		Opening:   opening.NewDesk(options.Log, opening.TakenWithin),
	})
	if err != nil {
		return err //nolint:wrapcheck // It says what failed.
	}
	// It stops when serving this computer fails too, or the runner would never end and be started again.
	reachable, stopListening := context.WithCancel(ctx)
	var listeners sync.WaitGroup
	listeners.Go(func() { listen(reachable, server, network, options) })
	defer listeners.Wait()
	defer stopListening()
	options.Log.Info("the runner started", "version", options.Version, "took", time.Since(started).Round(time.Millisecond))
	if err := tellReady(ctx); err != nil {
		return err
	}
	if options.serving != nil {
		options.serving(listener)
	}
	err = server.Serve(ctx, listener)
	kept.Wait()
	options.Log.Info("the runner stopped", "after", time.Since(started).Round(time.Second))
	return err //nolint:wrapcheck // It says what failed.
}

// listen reads the runner's key, and then opens the chosen addresses. The Keychain can hold up whoever
// reads it until someone answers its question, so clients on this computer are served meanwhile.
func listen(ctx context.Context, server *connections.Server, network *listening.Listeners, options Options) {
	found := make(chan *identity.Identity, 1)
	go func() {
		own, err := identity.Load(options.Secrets)
		if err != nil {
			options.Log.Error("no device can connect without the runner's key", "error", err)
		}
		found <- own
	}()
	select {
	case <-ctx.Done():
	case own := <-found:
		if own != nil {
			server.UseIdentity(own)
		}
		network.Run(ctx, own != nil)
	}
}

// ComputerName leaves out the domain, which a Mac adds to its name, as in Desk.local.
func ComputerName() string {
	name, err := os.Hostname()
	if err != nil {
		return "This computer"
	}
	name, _, _ = strings.Cut(name, ".")
	return name
}
