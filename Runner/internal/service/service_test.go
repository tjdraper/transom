package service

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"net"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/command"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/secrets"
)

var self = protocol.ClientInfo{Kind: "command", Version: "1.0", Platform: Platform}

// A test's own temporary folder has too long a path for a socket on a Mac.
func shortFolder(t *testing.T) string {
	t.Helper()
	folder, err := os.MkdirTemp("/tmp", "transom")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.RemoveAll(folder) })
	return folder
}

// optionsFor keeps the runner's key in a file, since a test never uses the real Keychain.
func optionsFor(folder string, log *slog.Logger) Options {
	return Options{DataFolder: folder, Version: "1.0", Log: log, Secrets: secrets.Files{Folder: filepath.Join(folder, "keys")}}
}

// runIn runs the runner until the test ends, or the function it returns is called.
func runIn(t *testing.T, folder string, log *slog.Logger) func() error {
	t.Helper()
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan error, 1)
	go func() { done <- Run(ctx, optionsFor(folder, log)) }()
	stop := sync.OnceValue(func() error { cancel(); return <-done })
	t.Cleanup(func() { _ = stop() })
	awaitRunner(t, folder)
	return stop
}

func awaitRunner(t *testing.T, folder string) {
	t.Helper()
	for range 500 {
		if _, err := command.Status(t.Context(), SocketPath(folder), self); err == nil {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatal("the runner didn't start")
}

func TestTheRunnerAnswersUntilItStops(t *testing.T) {
	// Arrange
	folder := filepath.Join(shortFolder(t), "runner")
	stop := runIn(t, folder, slog.New(slog.DiscardHandler))

	// Act
	text, err := command.Status(t.Context(), SocketPath(folder), self)
	stopped := stop()
	_, after := command.Status(t.Context(), SocketPath(folder), self)

	// Assert
	if err != nil || !strings.Contains(text, "version 1.0") {
		t.Errorf("status got %q, %v", text, err)
	}
	if stopped != nil {
		t.Errorf("the runner ended with %v", stopped)
	}
	if !errors.Is(after, command.ErrNotRunning) {
		t.Errorf("after it stopped, status got %v", after)
	}
}

func TestOnlyItsUserCanOpenTheDataFolder(t *testing.T) {
	// Arrange
	folder := shortFolder(t)
	if err := os.Chmod(folder, 0o755); err != nil { //nolint:gosec // G302: the runner has to tighten this.
		t.Fatal(err)
	}

	// Act
	runIn(t, folder, slog.New(slog.DiscardHandler))

	// Assert
	info, err := os.Stat(folder)
	if err != nil {
		t.Fatal(err)
	}
	if info.Mode().Perm() != 0o700 {
		t.Errorf("the data folder's mode is %v", info.Mode().Perm())
	}
}

func TestASecondRunnerRefusesAndLeavesTheFirstRunning(t *testing.T) {
	// Arrange
	folder := shortFolder(t)
	runIn(t, folder, slog.New(slog.DiscardHandler))

	// Act
	err := Run(t.Context(), optionsFor(folder, slog.New(slog.DiscardHandler)))

	// Assert
	if !errors.Is(err, ErrAlreadyRunning) {
		t.Errorf("got %v", err)
	}
	if _, err := command.Status(t.Context(), SocketPath(folder), self); err != nil {
		t.Errorf("the first one stopped answering: %v", err)
	}
}

func TestARunnerThatCannotStartDoesNotNameThePath(t *testing.T) {
	// Arrange
	file := filepath.Join(shortFolder(t), "client-work")
	if err := os.WriteFile(file, nil, 0o600); err != nil {
		t.Fatal(err)
	}

	// Act
	err := Run(t.Context(), optionsFor(filepath.Join(file, "runner"), slog.New(slog.DiscardHandler)))

	// Assert
	if err == nil || strings.Contains(err.Error(), "client-work") {
		t.Errorf("got %v", err)
	}
}

type safeBuffer struct {
	mu   sync.Mutex
	text bytes.Buffer
}

func (b *safeBuffer) Write(p []byte) (int, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.text.Write(p) //nolint:wrapcheck // It never fails.
}

func TestTheLogHoldsNoPathsOrNames(t *testing.T) {
	// Arrange
	folder := shortFolder(t)
	project := filepath.Join(folder, "client-work")
	if err := os.Mkdir(project, 0o700); err != nil {
		t.Fatal(err)
	}
	var log safeBuffer
	stop := runIn(t, folder, slog.New(slog.NewTextHandler(&log, nil)))

	// Act
	name := protocol.ClientInfo{Kind: "sams-laptop", Version: "1.0", Platform: Platform}
	if _, err := command.Status(t.Context(), SocketPath(folder), name); err != nil {
		t.Fatal(err)
	}
	client, err := openProject(t.Context(), SocketPath(folder), project)
	if err != nil {
		t.Fatal(err)
	}
	if err := os.Remove(project); err != nil {
		t.Fatal(err)
	}
	time.Sleep(300 * time.Millisecond)
	_ = client.Close()
	if err := stop(); err != nil {
		t.Fatal(err)
	}

	// Assert
	text := log.text.String()
	if !strings.Contains(text, "started watching a project") || !strings.Contains(text, "a project's folder is gone") {
		t.Errorf("the log lacks what happened to the project: %s", text)
	}
	if !strings.Contains(text, "the runner started") || !strings.Contains(text, "a client connected") {
		t.Errorf("the log lacks what happened: %s", text)
	}
	home, err := os.UserHomeDir()
	if err != nil {
		t.Fatal(err)
	}
	for _, private := range []string{folder, home, "client-work", "sams-laptop", ComputerName()} {
		if strings.Contains(text, private) {
			t.Errorf("the log holds %q: %s", private, text)
		}
	}
}

type noSecrets struct{ secrets.Store }

func (noSecrets) Load(string) ([]byte, error) { return nil, errors.New("the Keychain is locked") }

func TestARunnerThatCannotReadItsKeyStillServesThisComputer(t *testing.T) {
	// Arrange
	folder := shortFolder(t)
	options := optionsFor(folder, slog.New(slog.DiscardHandler))
	options.Secrets = noSecrets{}
	ctx, cancel := context.WithCancel(t.Context())
	done := make(chan error, 1)
	go func() { done <- Run(ctx, options) }()
	awaitRunner(t, folder)

	// Act
	conn, err := (&net.Dialer{}).DialContext(t.Context(), "unix", SocketPath(folder))
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = conn.Close() }()
	if err := listenOnNothingReal(conn); err != nil {
		t.Fatal(err)
	}
	text, err := command.Status(t.Context(), SocketPath(folder), self)

	// Assert
	if err != nil || !strings.Contains(text, "couldn't read its key") {
		t.Errorf("got %q, %v", text, err)
	}
	cancel()
	if err := <-done; err != nil {
		t.Errorf("it ended with %v", err)
	}
}

func TestARunnerWhoseSocketFailsEnds(t *testing.T) {
	// Arrange
	options := optionsFor(shortFolder(t), slog.New(slog.DiscardHandler))
	options.serving = func(listener net.Listener) { _ = listener.Close() }
	done := make(chan error, 1)

	// Act
	go func() { done <- Run(t.Context(), options) }()

	// Assert
	select {
	case err := <-done:
		if err == nil {
			t.Error("it ended as if it had been stopped")
		}
	case <-time.After(5 * time.Second):
		t.Error("it's still running, so nothing would start it again")
	}
}
