package service

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/command"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/secrets"
)

const rightPassword = "made-up password"

// onePassword takes one password as proof.
type onePassword struct{}

func (onePassword) Kind(context.Context) string { return "accountPassword" }

func (onePassword) Prove(_ context.Context, given protocol.Presence) *protocol.Error {
	if given.Kind != "accountPassword" || given.Password != rightPassword {
		return protocol.PresenceFailed()
	}
	return nil
}

func (onePassword) Change(context.Context, string, string) *protocol.Error {
	return protocol.NoPairingPassword()
}

// typing is a terminal where a test types.
type typing struct {
	isScript bool

	mu        sync.Mutex
	passwords []string
	said      strings.Builder
}

func (t *typing) IsInteractive() bool { return !t.isScript }

func (t *typing) Size() (columns, rows int) { return 0, 0 }

func (t *typing) ReadPassword(context.Context, string) (string, error) {
	t.mu.Lock()
	defer t.mu.Unlock()
	if len(t.passwords) == 0 {
		return "", errors.New("nothing more is typed")
	}
	typed := t.passwords[0]
	t.passwords = t.passwords[1:]
	return typed, nil
}

func (t *typing) Say(text string) {
	t.mu.Lock()
	defer t.mu.Unlock()
	t.said.WriteString(text)
}

// code waits for the pairing code to be shown.
func (t *typing) code(test *testing.T) string {
	test.Helper()
	for range 500 {
		t.mu.Lock()
		said := t.said.String()
		t.mu.Unlock()
		for line := range strings.Lines(said) {
			if strings.HasPrefix(line, "transom-pair-1.") {
				return line
			}
		}
		time.Sleep(10 * time.Millisecond)
	}
	test.Fatal("no code was shown")
	return ""
}

type outcome struct {
	text string
	err  error
}

// startPairable starts a runner that listens on this computer's own address, with a terminal at it.
func startPairable(t *testing.T, passwords ...string) (command.Command, *typing) {
	t.Helper()
	folder := shortFolder(t)
	options := optionsFor(folder, slog.New(slog.DiscardHandler))
	options.presence = onePassword{}
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan error, 1)
	go func() { done <- Run(ctx, options) }()
	t.Cleanup(func() {
		cancel()
		if err := <-done; err != nil {
			t.Errorf("the runner ended with %v", err)
		}
	})
	awaitRunner(t, folder)
	terminal := &typing{passwords: passwords}
	return command.Command{Socket: SocketPath(folder), Client: self, Terminal: terminal, Name: "Desk"}, terminal
}

func listenHere(t *testing.T, there command.Command) {
	t.Helper()
	for range 10 {
		free, err := (&net.ListenConfig{}).Listen(t.Context(), "tcp4", "127.0.0.1:0")
		if err != nil {
			t.Fatal(err)
		}
		address := free.Addr().String()
		_ = free.Close()
		text, err := there.Listen(t.Context(), []string{address})
		if err != nil {
			t.Fatal(err)
		}
		// Another program can take the port in between.
		if strings.Contains(text, "listening") {
			return
		}
	}
	t.Fatal("no port was free")
}

func anotherComputer(t *testing.T) command.Command {
	t.Helper()
	folder := filepath.Join(t.TempDir(), "command")
	return command.Command{
		Client: self, Terminal: &typing{}, Name: "Laptop", Folder: folder, Secrets: secrets.Files{Folder: filepath.Join(folder, "keys")},
	}
}

func TestOneComputerPairsWithAnotherUntilItIsRevoked(t *testing.T) {
	t.Parallel()
	// Arrange
	there, terminal := startPairable(t, "wrong", rightPassword)
	here := anotherComputer(t)
	listenHere(t, there)
	opened := make(chan outcome, 1)
	go func() {
		text, err := there.OpenPairing(t.Context())
		opened <- outcome{text, err}
	}()

	// Act
	code := terminal.code(t)
	pairedText, pairedErr := here.Pair(t.Context(), code)
	shown := <-opened
	_, usedErr := anotherComputer(t).Pair(t.Context(), code)
	status, statusErr := here.StatusOf(t.Context(), ComputerName())
	devices, devicesErr := there.Devices(t.Context())
	_, revokeErr := there.Revoke(t.Context(), "laptop")
	_, afterwards := here.StatusOf(t.Context(), ComputerName())
	_, forgetErr := here.Forget(ComputerName())
	left, _ := here.Runners()

	// Assert
	for _, err := range []error{pairedErr, shown.err, statusErr, devicesErr, revokeErr, forgetErr} {
		if err != nil {
			t.Error(err)
		}
	}
	if !strings.Contains(pairedText, "is paired with") || shown.text != "Laptop is paired.\n" {
		t.Errorf("got %q here, and %q there", pairedText, shown.text)
	}
	if usedErr == nil || !strings.Contains(usedErr.Error(), "refused the code") {
		t.Errorf("a used code got %v", usedErr)
	}
	if !strings.Contains(status, "version 1.0") || !strings.Contains(devices, "Laptop") {
		t.Errorf("got status %q, and devices %q", status, devices)
	}
	if afterwards == nil || !strings.Contains(afterwards.Error(), "refused this computer") {
		t.Errorf("once revoked, got %v", afterwards)
	}
	if !strings.Contains(left, "isn't paired") {
		t.Errorf("once forgotten, got %q", left)
	}
	if strings.Contains(terminal.said.String(), rightPassword) {
		t.Error("the password was shown")
	}
}

func TestAnotherRunnersKeyIsRefusedBeforeAnythingIsSent(t *testing.T) {
	t.Parallel()
	// Arrange
	there, terminal := startPairable(t, rightPassword)
	listenHere(t, there)
	ctx, cancel := context.WithCancel(t.Context())
	opened := make(chan outcome, 1)
	go func() {
		text, err := there.OpenPairing(ctx)
		opened <- outcome{text, err}
	}()
	code, err := protocol.DecodePairingCode(terminal.code(t))
	if err != nil {
		t.Fatal(err)
	}
	code.KeyHash = protocol.KeyHash([]byte("another"))
	changed, err := code.Encode()
	if err != nil {
		t.Fatal(err)
	}

	// Act
	_, err = anotherComputer(t).Pair(t.Context(), changed)
	cancel()
	waited := <-opened

	// Assert
	if err == nil || !strings.Contains(err.Error(), "another computer answered") {
		t.Errorf("got %v", err)
	}
	if !errors.Is(waited.err, context.Canceled) {
		t.Errorf("the window wasn't still open: %+v", waited)
	}
	if devices, _ := there.Devices(t.Context()); devices != "No device is paired.\n" {
		t.Errorf("got %q", devices)
	}
}

func TestPairingSaysWhatIsMissing(t *testing.T) {
	t.Parallel()
	there, terminal := startPairable(t, "wrong", "wrong", "wrong", rightPassword)

	_, unheard := there.OpenPairing(t.Context())
	listenHere(t, there)
	_, wrong := there.OpenPairing(t.Context())
	terminal.isScript = true
	_, script := there.OpenPairing(t.Context())
	_, listening := there.Listen(t.Context(), nil)

	tests := map[string]struct {
		err  error
		want string
	}{
		"nothing listens":     {unheard, "transom listen"},
		"three wrong ones":    {wrong, "didn't prove"},
		"no terminal":         {script, "at a terminal"},
		"listening, the same": {listening, "at a terminal"},
	}
	for name, test := range tests {
		if test.err == nil || !strings.Contains(test.err.Error(), test.want) {
			t.Errorf("%s: got %v", name, test.err)
		}
	}
	if len(terminal.passwords) != 1 {
		t.Errorf("%d passwords are left to type", len(terminal.passwords))
	}
}

func TestTheLogHoldsNoCodeTokenPasswordOrDeviceName(t *testing.T) {
	t.Parallel()
	// Arrange
	folder := shortFolder(t)
	var log safeBuffer
	options := optionsFor(folder, slog.New(slog.NewTextHandler(&log, &slog.HandlerOptions{Level: slog.LevelDebug})))
	options.presence = onePassword{}
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan error, 1)
	go func() { done <- Run(ctx, options) }()
	awaitRunner(t, folder)
	terminal := &typing{passwords: []string{rightPassword}}
	there := command.Command{Socket: SocketPath(folder), Client: self, Terminal: terminal, Name: "Desk"}
	listenHere(t, there)
	go func() { _, _ = there.OpenPairing(t.Context()) }()
	text := terminal.code(t)
	here := anotherComputer(t)
	here.Name = "sams-laptop"

	// Act
	if _, err := here.Pair(t.Context(), text); err != nil {
		t.Fatal(err)
	}
	if _, err := there.Revoke(t.Context(), "sams-laptop"); err != nil {
		t.Fatal(err)
	}
	_, _ = here.StatusOf(t.Context(), ComputerName())
	cancel()
	if err := <-done; err != nil {
		t.Fatal(err)
	}

	// Assert
	code, err := protocol.DecodePairingCode(text)
	if err != nil {
		t.Fatal(err)
	}
	said, err := json.Marshal(log.text.String())
	if err != nil {
		t.Fatal(err)
	}
	for _, private := range []string{code.Token, code.KeyHash, strings.TrimSpace(text), rightPassword, "sams-laptop", "127.0.0.1", folder} {
		if strings.Contains(string(said), private) {
			t.Errorf("the log holds %q", private)
		}
	}
	for _, event := range []string{"a pairing window opened", "a device was paired", "a device was revoked", "tried to sign in"} {
		if !strings.Contains(string(said), event) {
			t.Errorf("the log lacks %q: %s", event, said)
		}
	}
}
