// Package connections serves the runner's clients, as Protocol/spec.md says.
package connections

import (
	"context"
	"errors"
	"fmt"
	"io/fs"
	"log/slog"
	"net"
	"os"
	"sync"
	"sync/atomic"
	"time"

	"github.com/tjdraper/transom/Runner/internal/comparing"
	"github.com/tjdraper/transom/Runner/internal/devices"
	"github.com/tjdraper/transom/Runner/internal/documents"
	"github.com/tjdraper/transom/Runner/internal/editorconfig"
	"github.com/tjdraper/transom/Runner/internal/files"
	"github.com/tjdraper/transom/Runner/internal/finding"
	"github.com/tjdraper/transom/Runner/internal/folders"
	"github.com/tjdraper/transom/Runner/internal/identity"
	"github.com/tjdraper/transom/Runner/internal/lastcommit"
	"github.com/tjdraper/transom/Runner/internal/listening"
	"github.com/tjdraper/transom/Runner/internal/opening"
	"github.com/tjdraper/transom/Runner/internal/pairing"
	"github.com/tjdraper/transom/Runner/internal/projects"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/questions"
	"github.com/tjdraper/transom/Runner/internal/signingin"
	"github.com/tjdraper/transom/Runner/internal/textsearch"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

const (
	// waitingAtMost is how many bytes can wait for a client before it's too slow to keep.
	waitingAtMost = 64 << 20

	// closingTakes is how long a client has to take its last messages.
	closingTakes = 2 * time.Second
)

// Options are what a server says of its runner, and what it answers with.
type Options struct {
	Runner   protocol.RunnerInfo
	Home     string
	Presence Presence
	Network  *listening.Listeners
	Devices  *devices.Store
	Projects *projects.Store
	Folders  *folders.Lister
	Files    *files.Files
	Commits  *lastcommit.Reader
	Comparer *comparing.Comparer

	EditorConfig *editorconfig.Reader

	Documents *documents.Store
	Names     *finding.Finder
	Texts     *textsearch.Searcher
	Questions *questions.Board
	Opening   *opening.Desk

	Watcher *watching.Watcher
	Log     *slog.Logger
}

// Presence asks for proof that a person is at the runner's computer.
type Presence interface {
	// Kind is the proof it wants.
	Kind(ctx context.Context) string
	Prove(ctx context.Context, given protocol.Presence) *protocol.Error
	// Change replaces the pairing password.
	Change(ctx context.Context, old, chosen string) *protocol.Error
}

// Server serves clients on this computer, and paired devices.
type Server struct {
	Options

	// identity is nil until the runner's key has been read, and no device is served before then.
	identity atomic.Pointer[identity.Identity]
	gate     *signingin.Gate
	windows  *pairing.Windows
	visitors visitors

	// user is the only one whose connections on the Unix socket are served.
	user          int
	handlers      map[string]handler
	waitingAtMost int

	mu       sync.Mutex
	open     map[*connection]struct{}
	stopping bool
	running  sync.WaitGroup

	// announcing keeps an older list of projects from being sent after a newer one.
	announcing sync.Mutex
	// telling does the same for the lists of files with unsaved edits.
	telling sync.Mutex
}

// NewServer makes a server for the user the runner runs as.
func NewServer(options Options) (*Server, error) {
	gate, err := signingin.NewGate(options.Devices)
	if err != nil {
		return nil, err //nolint:wrapcheck // It says what failed.
	}
	server := &Server{
		gate: gate, windows: pairing.NewWindows(), visitors: visitors{signingInTakes: signingInTakes},
		Options: options, user: os.Getuid(), handlers: handlers,
		waitingAtMost: waitingAtMost, open: map[*connection]struct{}{},
	}
	options.Projects.WhenChanged(func() {
		go func() {
			server.announceProjects()
			// A file is in another list once its project is added or removed.
			server.announceUnsaved()
		}()
	})
	options.Documents.WhenListChanges(server.announceUnsaved)
	return server, nil
}

// UseIdentity lets devices connect, now that the runner's key has been read.
func (s *Server) UseIdentity(own *identity.Identity) {
	s.identity.Store(own)
}

// keyHash is empty while the runner has no key.
func (s *Server) keyHash() string {
	if own := s.identity.Load(); own != nil {
		return own.KeyHash
	}
	return ""
}

// announceProjects sends every client the whole list.
func (s *Server) announceProjects() {
	s.announcing.Lock()
	defer s.announcing.Unlock()
	list := protocol.ProjectList{Projects: s.Projects.List(context.Background())}
	s.mu.Lock()
	defer s.mu.Unlock()
	for client := range s.open {
		if client.signedIn.Load() {
			client.notify("projects/changed", list)
		}
	}
}

// Listen makes the Unix socket at path, which only its user can open. It replaces one left there,
// so the caller has to know that no other runner is using it.
func Listen(ctx context.Context, path string) (*net.UnixListener, error) {
	if err := os.Remove(path); err != nil && !errors.Is(err, fs.ErrNotExist) {
		return nil, fmt.Errorf("removing the socket a stopped runner left: %w", withoutPath(err))
	}
	listener, err := (&net.ListenConfig{}).Listen(ctx, "unix", path)
	if err != nil {
		return nil, fmt.Errorf("opening the runner's socket: %w", withoutPath(err))
	}
	// The folder it's in is private already. This keeps the socket private if that's ever loosened.
	if err := os.Chmod(path, 0o600); err != nil {
		_ = listener.Close()
		return nil, fmt.Errorf("restricting the runner's socket: %w", withoutPath(err))
	}
	unix, ok := listener.(*net.UnixListener)
	if !ok {
		_ = listener.Close()
		return nil, errors.New("opening the runner's socket: it isn't a Unix socket")
	}
	return unix, nil
}

// withoutPath leaves the path out of a system error, since it ends up in the log.
func withoutPath(err error) error {
	var path *fs.PathError
	var network *net.OpError
	switch {
	case errors.As(err, &path):
		return path.Err
	case errors.As(err, &network):
		return network.Err
	default:
		return err
	}
}

// Serve serves connections until ctx is cancelled. It then tells every client that the runner is
// stopping, and returns once they're all closed.
func (s *Server) Serve(ctx context.Context, listener *net.UnixListener) error {
	defer context.AfterFunc(ctx, func() { _ = listener.Close() })()
	for {
		conn, err := listener.AcceptUnix()
		if err != nil {
			s.stop()
			if ctx.Err() != nil {
				return nil
			}
			return fmt.Errorf("accepting a connection: %w", withoutPath(err))
		}
		s.running.Go(func() { s.serve(conn) })
	}
}

func (s *Server) serve(conn *net.UnixConn) {
	user, err := userOf(conn)
	if err != nil || user != s.user {
		s.Log.Warn("refused a connection from another user", "known", err == nil)
		_ = conn.Close()
		return
	}
	client := newLocalConnection(s, conn)
	if !s.add(client) {
		_ = conn.Close()
		return
	}
	client.serve()
	s.remove(client)
}

func (s *Server) remove(client *connection) {
	s.mu.Lock()
	defer s.mu.Unlock()
	delete(s.open, client)
}

func (s *Server) add(client *connection) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.stopping {
		return false
	}
	s.open[client] = struct{}{}
	return true
}

func (s *Server) stop() {
	s.mu.Lock()
	s.stopping = true
	for client := range s.open {
		client.end("runnerStopping")
	}
	s.mu.Unlock()
	s.visitors.closeAll()
	s.running.Wait()
}
