package connections

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/comparing"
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
	"github.com/tjdraper/transom/Runner/internal/opening"
	"github.com/tjdraper/transom/Runner/internal/projects"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/questions"
	"github.com/tjdraper/transom/Runner/internal/repositories"
	"github.com/tjdraper/transom/Runner/internal/secrets"
	"github.com/tjdraper/transom/Runner/internal/textsearch"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

const hello = `{"jsonrpc":"2.0","id":1,"method":"hello","params":{"protocol":{"version":1,"oldest":1},` +
	`"features":[],"client":{"kind":"app","version":"1.0","platform":"macOS"},"interactive":true}}`

// madeUpPresence takes one password as proof.
type madeUpPresence struct{}

const rightPassword = "made-up password"

func (madeUpPresence) Kind(context.Context) string { return "accountPassword" }

func (madeUpPresence) Prove(_ context.Context, given protocol.Presence) *protocol.Error {
	if given.Kind != "accountPassword" || given.Password != rightPassword {
		return protocol.PresenceFailed()
	}
	return nil
}

func (madeUpPresence) Change(_ context.Context, old, _ string) *protocol.Error {
	if old != rightPassword {
		return protocol.PresenceFailed()
	}
	return nil
}

type runningServer struct {
	folder string
	socket string
	stop   context.CancelFunc
	done   chan error
}

func start(t *testing.T, change func(*Server)) runningServer {
	t.Helper()
	// A test's own temporary folder has too long a path for a socket on a Mac.
	folder, err := os.MkdirTemp("/tmp", "transom")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.RemoveAll(folder) })
	return startIn(t, folder, change)
}

// startIn starts a runner on what another left in its data folder.
func startIn(t *testing.T, folder string, change func(*Server)) runningServer {
	t.Helper()
	return startKeeping(t, folder, 0, change)
}

// startKeeping does too, and takes documents over a size for large ones. 0 is the usual.
func startKeeping(t *testing.T, folder string, small int64, change func(*Server)) runningServer {
	t.Helper()
	log := slog.New(slog.DiscardHandler)
	reached, watcher := access.New("/home/sam"), watching.New()
	kept, err := projects.Load(projects.Options{DataFolder: folder, Access: reached, Watcher: watcher, Log: log})
	if err != nil {
		t.Fatal(err)
	}
	user := repositories.NewUser(reached)
	rules := &ignoring.Finder{User: user, Projects: kept.Folders}
	kept.UseRules(rules)
	open, err := documents.Load(documents.Options{DataFolder: folder, Access: reached, Watcher: watcher, Log: log, Name: "Desk", SmallAtMost: small})
	if err != nil {
		t.Fatal(err)
	}
	paired, err := devices.Load(folder, log)
	if err != nil {
		t.Fatal(err)
	}
	var server *Server
	network, err := listening.Load(listening.Options{
		DataFolder: folder, Log: log, Serve: func(conn net.Conn) { server.ServeNetwork(conn) },
	})
	if err != nil {
		t.Fatal(err)
	}
	own, err := identity.Load(secrets.Files{Folder: filepath.Join(folder, "keys")})
	if err != nil {
		t.Fatal(err)
	}
	server, err = NewServer(Options{
		Runner: protocol.RunnerInfo{Name: "Desk", Version: "1.0", Platform: "linux"}, Home: "/home/sam",
		Presence: madeUpPresence{}, Network: network, Devices: paired, Projects: kept, Folders: folders.NewLister(reached, rules),
		Files:   files.New(files.Options{Access: reached, Log: log, DataFolder: folder, WithoutEdits: open.WithoutEdits}),
		Commits: &lastcommit.Reader{Access: reached, User: user, Rules: rules}, Watcher: watcher, Log: log, Documents: open,
		Comparer: &comparing.Comparer{Access: reached, User: user, Rules: rules, Watcher: watcher, Log: log},
		Names:    finding.New(reached, rules, log), Texts: &textsearch.Searcher{Access: reached, Rules: rules, Documents: open},
		EditorConfig: &editorconfig.Reader{Access: reached},
		Questions:    questions.NewBoard(log),
		Opening:      opening.NewDesk(log, opening.TakenWithin),
	})
	if err != nil {
		t.Fatal(err)
	}
	server.UseIdentity(own)
	if change != nil {
		change(server)
	}
	running := runningServer{folder: folder, socket: filepath.Join(folder, "runner.sock"), done: make(chan error, 1)}
	listener, err := Listen(t.Context(), running.socket)
	if err != nil {
		t.Fatal(err)
	}
	ctx, stop := context.WithCancel(context.Background())
	running.stop = stop
	var finished sync.WaitGroup
	finished.Go(func() { network.Run(ctx, true) })
	finished.Go(func() { running.done <- server.Serve(ctx, listener) })
	t.Cleanup(func() { stop(); finished.Wait(); _ = open.Close() })
	return running
}

type testClient struct {
	t    *testing.T
	conn net.Conn
}

func (r runningServer) connect(t *testing.T) testClient {
	t.Helper()
	conn, err := (&net.Dialer{}).DialContext(t.Context(), "unix", r.socket)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = conn.Close() })
	if err := conn.SetDeadline(time.Now().Add(10 * time.Second)); err != nil {
		t.Fatal(err)
	}
	return testClient{t: t, conn: conn}
}

func (r runningServer) greeted(t *testing.T) testClient {
	t.Helper()
	client := r.connect(t)
	client.send(hello)
	if answer := client.receive(); answer.IsRefused() {
		t.Fatalf("hello was refused: %v", answer.Error)
	}
	return client
}

func (c testClient) send(message string) {
	c.t.Helper()
	if err := protocol.WriteMessage(c.conn, []byte(message)); err != nil {
		c.t.Fatal(err)
	}
}

func (c testClient) receive() protocol.Envelope {
	c.t.Helper()
	body, err := protocol.ReadMessage(c.conn, protocol.MaxMessageSize)
	if err != nil {
		c.t.Fatal(err)
	}
	envelope, err := protocol.DecodeEnvelope(body)
	if err != nil {
		c.t.Fatal(err)
	}
	return envelope
}

func (c testClient) expectClosed() {
	c.t.Helper()
	body, err := protocol.ReadMessage(c.conn, protocol.MaxMessageSize)
	var network net.Error
	if err == nil {
		c.t.Fatalf("got %s, want a closed connection", body)
	}
	if errors.As(err, &network) && network.Timeout() {
		c.t.Fatal("the connection is still open")
	}
}

func TestAClientAsksHowTheRunnerIsSetUp(t *testing.T) {
	// Arrange
	server := start(t, nil)
	client := server.connect(t)

	// Act
	client.send(`{"jsonrpc":"2.0","id":0,"method":"health"}`)
	health := client.receive()
	client.send(hello)
	greeting := client.receive()
	client.send(`{"jsonrpc":"2.0","id":2,"method":"runner/status","params":{}}`)
	status := client.receive()

	// Assert
	if string(health.Result) != "{}" {
		t.Errorf("health got %s", health.Result)
	}
	want := `{"protocol":{"version":1,"oldest":1},"features":[],"signedIn":true,"runner":{"name":"Desk","version":"1.0","platform":"linux"}}`
	if string(greeting.Result) != want {
		t.Errorf("hello got %s", greeting.Result)
	}
	want = `{"runner":{"name":"Desk","version":"1.0","platform":"linux"},"keyHash":"` + keyHashIn(t, server.folder) +
		`","home":"/home/sam","presence":"accountPassword","listeners":[],"hasTrash":`
	// Whether there's a trash is up to the computer.
	if !strings.HasPrefix(string(status.Result), want) {
		t.Errorf("runner/status got %s", status.Result)
	}
}

func TestAnotherUserIsRefusedUnanswered(t *testing.T) {
	// Arrange
	server := start(t, func(s *Server) { s.user++ })
	client := server.connect(t)

	// Act
	_ = protocol.WriteMessage(client.conn, []byte(hello))

	// Assert
	client.expectClosed()
}

func TestAConnectionThatDoesNotStartProperlyIsClosedUnanswered(t *testing.T) {
	tests := map[string]string{
		"a request before hello":      `{"jsonrpc":"2.0","id":1,"method":"runner/status","params":{}}`,
		"an unknown request":          `{"jsonrpc":"2.0","id":1,"method":"made/up","params":{}}`,
		"a notification before hello": `{"jsonrpc":"2.0","method":"cancel","params":{"id":1}}`,
		"hello as a notification":     `{"jsonrpc":"2.0","method":"hello","params":{}}`,
		"a list":                      `[]`,
	}
	server := start(t, nil)
	for name, message := range tests {
		t.Run(name, func(t *testing.T) {
			// Arrange
			client := server.connect(t)

			// Act
			client.send(message)

			// Assert
			client.expectClosed()
		})
	}
}

func TestAMessageOverTheLimitClosesTheConnectionBeforeItsBody(t *testing.T) {
	// Arrange
	client := start(t, nil).greeted(t)

	// Act
	if _, err := client.conn.Write([]byte{0x01, 0x00, 0x00, 0x01}); err != nil {
		t.Fatal(err)
	}

	// Assert
	client.expectClosed()
}

func TestAClientTooOldIsToldBeforeItIsClosed(t *testing.T) {
	// Arrange
	client := start(t, nil).connect(t)

	// Act
	client.send(strings.Replace(hello, `"version":1,"oldest":1`, `"version":9,"oldest":8`, 1))
	answer := client.receive()

	// Assert
	if answer.IsRefused() || !strings.Contains(string(answer.Result), `"version":1`) {
		t.Errorf("got %+v", answer)
	}
	client.expectClosed()
}

func TestWhatIsNotAProperRequestIsRefused(t *testing.T) {
	tests := map[string]struct {
		message string
		code    protocol.Code
	}{
		"an unknown method":       {`{"jsonrpc":"2.0","id":2,"method":"made/up","params":{}}`, protocol.CodeMethodNotFound},
		"one only a runner sends": {`{"jsonrpc":"2.0","id":2,"method":"open/requested","params":{}}`, protocol.CodeMethodNotFound},
		"a second hello":          {strings.Replace(hello, `"id":1`, `"id":2`, 1), protocol.CodeMethodNotFound},
		"no method":               {`{"jsonrpc":"2.0","id":2}`, protocol.CodeInvalidRequest},
		"another kind of RPC":     {`{"jsonrpc":"1.0","id":2,"method":"ping"}`, protocol.CodeInvalidRequest},
		"an ID below zero":        {`{"jsonrpc":"2.0","id":-2,"method":"ping"}`, protocol.CodeInvalidRequest},
		"parameters in a list":    {`{"jsonrpc":"2.0","id":2,"method":"ping","params":[]}`, protocol.CodeInvalidRequest},
		"parameters of any kind":  {`{"jsonrpc":"2.0","id":2,"method":"folders/list","params":{"folders":7}}`, protocol.CodeInvalidParams},
		"a relative path": {
			`{"jsonrpc":"2.0","id":2,"method":"folders/list","params":{"folders":[{"path":"shop"}]}}`, protocol.CodeInvalidParams,
		},
	}
	server := start(t, nil)
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			// Arrange
			client := server.greeted(t)

			// Act
			client.send(test.message)
			answer := client.receive()

			// Assert
			if !answer.IsRefused() || answer.Error.Code != test.code {
				t.Errorf("got %+v, want %v", answer, test.code)
			}
			client.send(`{"jsonrpc":"2.0","id":3,"method":"ping"}`)
			if after := client.receive(); after.IsRefused() {
				t.Errorf("ping was refused afterwards: %v", after.Error)
			}
		})
	}
}

func TestCancellingStopsARequestWithoutHoldingUpOthers(t *testing.T) {
	// Arrange
	server := start(t, func(s *Server) {
		s.handlers = map[string]handler{
			"ping": handled(nothing),
			"projects/list": func(ctx context.Context, _ *connection, _ any) (any, *protocol.Error) {
				<-ctx.Done()
				return nil, protocol.Cancelled()
			},
		}
	})
	client := server.greeted(t)

	// Act
	client.send(`{"jsonrpc":"2.0","id":2,"method":"projects/list"}`)
	client.send(`{"jsonrpc":"2.0","id":3,"method":"ping"}`)
	first := client.receive()
	client.send(`{"jsonrpc":"2.0","method":"cancel","params":{"id":2}}`)
	second := client.receive()

	// Assert
	if *first.ID != 3 {
		t.Errorf("request %d was answered first, want 3", *first.ID)
	}
	if *second.ID != 2 || !second.IsRefused() || second.Error.Code != protocol.CodeCancelled {
		t.Errorf("the cancelled request got %+v", second)
	}
}

func TestStoppingTellsEveryClient(t *testing.T) {
	// Arrange
	server := start(t, nil)
	clients := []testClient{server.greeted(t), server.greeted(t)}

	// Act
	server.stop()

	// Assert
	for _, client := range clients {
		message := client.receive()
		if message.Method != "connection/closing" || string(message.Params) != `{"reason":"runnerStopping"}` {
			t.Errorf("got %+v", message)
		}
		client.expectClosed()
	}
	if err := <-server.done; err != nil {
		t.Errorf("serving ended with %v", err)
	}
}

func TestAClientThatTakesNothingIsClosed(t *testing.T) {
	// Arrange
	server := start(t, func(s *Server) {
		s.waitingAtMost = 4 << 20
		s.handlers = map[string]handler{
			"projects/list": func(context.Context, *connection, any) (any, *protocol.Error) {
				return strings.Repeat("x", 1<<20), nil
			},
		}
	})
	client := server.greeted(t)

	// Act
	for id := range 20 {
		message, err := json.Marshal(protocol.Envelope{JSONRPC: "2.0", ID: new(int64(id + 2)), Method: "projects/list"})
		if err != nil {
			t.Fatal(err)
		}
		if protocol.WriteMessage(client.conn, message) != nil {
			break
		}
	}

	// Assert
	time.Sleep(closingTakes + time.Second)
	taken, err := io.Copy(io.Discard, client.conn)
	var network net.Error
	if errors.As(err, &network) && network.Timeout() {
		t.Error("the connection is still open")
	}
	if taken > 6<<20 {
		t.Errorf("%d bytes were kept for a client that took none", taken)
	}
}

func TestTheSocketIsOnlyItsUsersAndReplacesOneLeftBehind(t *testing.T) {
	// Arrange
	folder, err := os.MkdirTemp("/tmp", "transom")
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = os.RemoveAll(folder) }()
	path := filepath.Join(folder, "runner.sock")
	left, err := Listen(t.Context(), path)
	if err != nil {
		t.Fatal(err)
	}
	left.SetUnlinkOnClose(false)
	_ = left.Close()

	// Act
	listener, err := Listen(t.Context(), path)

	// Assert
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = listener.Close() }()
	info, err := os.Stat(path)
	if err != nil {
		t.Fatal(err)
	}
	if info.Mode().Perm() != 0o600 {
		t.Errorf("the socket's mode is %v", info.Mode().Perm())
	}
}
