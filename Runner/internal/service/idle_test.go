package service

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"log/slog"
	"net"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"runtime/debug"
	"syscall"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/command"
	"github.com/tjdraper/transom/Runner/internal/protocol"
)

const (
	idleKind   = "TRANSOM_IDLE_KIND"
	idleFolder = "TRANSOM_IDLE_FOLDER"

	// idleFor is long enough for a timer that repeats every few seconds to stand out.
	idleFor = 20 * time.Second

	// extraSwitches is how many more context switches than Go's own count as idle. Each time a
	// repeating timer fires, it takes at least four.
	extraSwitches = 8

	// idleTries allows for something real happening meanwhile, such as an address changing. A
	// repeating timer fails every one.
	idleTries = 3
)

// The idle test starts this program again, as a process that does nothing but what's being measured.
func TestMain(m *testing.M) {
	if kind := os.Getenv(idleKind); kind != "" {
		os.Exit(beIdle(kind, os.Getenv(idleFolder)))
	}
	os.Exit(m.Run())
}

func TestAnIdleRunnerWakesNoMoreThanGoItself(t *testing.T) {
	t.Parallel()
	var idle, runner, watching, ticking int
	for try := range idleTries {
		// Arrange
		folder := shortFolder(t)

		// Act
		counts := make(chan map[string]int, 4)
		for _, kind := range []string{"nothing", "runner", "watching", "ticking"} {
			go func() { counts <- map[string]int{kind: switchesWhileIdle(t, kind, filepath.Join(folder, kind))} }()
		}
		found := map[string]int{}
		for range 4 {
			for kind, count := range <-counts {
				found[kind] = count
			}
		}
		idle, runner, watching, ticking = found["nothing"], found["runner"], found["watching"], found["ticking"]
		t.Logf("try %d: Go alone switched %d times, the runner %d, one watching a project %d, and one with a timer %d",
			try+1, idle, runner, watching, ticking)

		// Assert
		if ticking-idle > extraSwitches && runner-idle <= extraSwitches && watching-idle <= extraSwitches {
			return
		}
	}
	if ticking-idle <= extraSwitches {
		t.Error("a repeating timer wasn't noticed, so this can't tell whether the runner has one")
	}
	if runner-idle > extraSwitches {
		t.Errorf("the runner switched %d times while idle, and Go alone %d", runner, idle)
	}
	if watching-idle > extraSwitches {
		t.Errorf("watching a project, the runner switched %d times while idle, and Go alone %d", watching, idle)
	}
}

func switchesWhileIdle(t *testing.T, kind, folder string) int {
	//nolint:gosec // G204: this test's own program.
	command := exec.CommandContext(t.Context(), os.Args[0])
	command.Env = append(os.Environ(), idleKind+"="+kind, idleFolder+"="+folder)
	command.Stderr = os.Stderr
	// Closing it ends the process.
	stdin, err := command.StdinPipe()
	if err != nil {
		t.Errorf("measuring %s: %v", kind, err)
		return 0
	}
	stdout, err := command.StdoutPipe()
	if err != nil {
		t.Errorf("measuring %s: %v", kind, err)
		return 0
	}
	if err := command.Start(); err != nil {
		t.Errorf("measuring %s: %v", kind, err)
		return 0
	}
	defer func() {
		_ = stdin.Close()
		_ = command.Wait()
	}()

	if !bufio.NewScanner(stdout).Scan() {
		t.Errorf("measuring %s: it never settled", kind)
		return 0
	}
	time.Sleep(time.Second)
	// Counted from outside. Asking the process would wake Go's own monitor, which can then switch some
	// 50 times before it sleeps again.
	before, err := contextSwitches(t.Context(), command.Process.Pid)
	if err != nil {
		t.Errorf("measuring %s: %v", kind, err)
		return 0
	}
	time.Sleep(idleFor)
	after, err := contextSwitches(t.Context(), command.Process.Pid)
	if err != nil {
		t.Errorf("measuring %s: %v", kind, err)
	}
	return after - before
}

// beIdle does what's being measured, and says when it has settled.
func beIdle(kind, folder string) int {
	// As the real one has, since listening for signals takes a goroutine.
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	switch kind {
	case "runner", "watching":
		client, err := startIdleRunner(ctx, folder)
		if err != nil {
			_, _ = fmt.Fprintln(os.Stderr, err)
			return 1
		}
		if kind == "runner" {
			_ = client.Close()
		} else {
			defer func() { _ = client.Close() }()
		}
	case "ticking":
		go func() {
			for range time.Tick(5 * time.Second) {
				continue
			}
		}()
	}
	// Go keeps waking for a while to give back the memory that starting up used, unless it's done now.
	debug.FreeOSMemory()
	time.Sleep(2 * time.Second)
	_, _ = fmt.Println("settled")
	_, _ = io.Copy(io.Discard, os.Stdin)
	return 0
}

// startIdleRunner starts a runner with an address chosen that the computer doesn't have, so it watches
// for it. It returns a client that has a project open, and follows folders in it.
func startIdleRunner(ctx context.Context, folder string) (net.Conn, error) {
	project := filepath.Join(folder, "project")
	if err := os.MkdirAll(filepath.Join(project, "src"), 0o700); err != nil { //nolint:gosec // G703: the test's own folder.
		return nil, err //nolint:wrapcheck // It says what failed.
	}
	go func() {
		_ = Run(ctx, optionsFor(folder, slog.New(slog.DiscardHandler)))
	}()
	for range 500 {
		if _, err := command.Status(ctx, SocketPath(folder), self); err == nil {
			return openProject(ctx, SocketPath(folder), project)
		}
		time.Sleep(10 * time.Millisecond)
	}
	return nil, command.ErrNotRunning
}

// listenOnNothingReal says hello, and chooses an address kept for documentation (RFC 5737).
func listenOnNothingReal(conn net.Conn) error {
	hello := protocol.Hello{Protocol: protocol.Current, Features: []string{}, Client: self, Interactive: true}
	if _, err := ask(conn, 1, "hello", hello); err != nil {
		return err
	}
	_, err := ask(conn, 2, "runner/setListeners", protocol.SetListeners{Addresses: []string{"192.0.2.1:4600"}, ByPerson: true})
	return err
}

func openProject(ctx context.Context, socket, folder string) (net.Conn, error) {
	conn, err := (&net.Dialer{}).DialContext(ctx, "unix", socket)
	if err != nil {
		return nil, err //nolint:wrapcheck // The same.
	}
	if err := listenOnNothingReal(conn); err != nil {
		return nil, err
	}
	answer, err := ask(conn, 3, "projects/add", protocol.Path{Path: folder})
	if err != nil {
		return nil, err
	}
	var added protocol.AddProjectResult
	if err := json.Unmarshal(answer, &added); err != nil {
		return nil, err //nolint:wrapcheck // The same.
	}
	if _, err := ask(conn, 4, "projects/open", protocol.ProjectID{ProjectID: added.Project.ProjectID}); err != nil {
		return nil, err
	}
	_, err = ask(conn, 5, "folders/list", protocol.ListFolders{
		Folders: []protocol.KnownFolder{{Path: folder}, {Path: filepath.Join(folder, "src")}}, Follow: true,
	})
	return conn, err
}

// ask makes one request, and passes over any notification before its answer.
func ask(conn net.Conn, id int64, method string, params any) (json.RawMessage, error) {
	encoded, err := json.Marshal(params)
	if err != nil {
		return nil, err //nolint:wrapcheck // The same.
	}
	message, err := json.Marshal(protocol.Envelope{JSONRPC: "2.0", ID: &id, Method: method, Params: encoded})
	if err != nil {
		return nil, err //nolint:wrapcheck // The same.
	}
	if err := protocol.WriteMessage(conn, message); err != nil {
		return nil, err //nolint:wrapcheck // The same.
	}
	for {
		body, err := protocol.ReadMessage(conn, protocol.MaxMessageSize)
		if err != nil {
			return nil, err //nolint:wrapcheck // The same.
		}
		answer, err := protocol.DecodeEnvelope(body)
		if err != nil {
			return nil, err //nolint:wrapcheck // The same.
		}
		if answer.ID != nil && answer.IsRefused() {
			return nil, answer.Error
		}
		if answer.ID != nil {
			return answer.Result, nil
		}
	}
}
