package command

import (
	"context"
	"errors"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// madeUpApp counts what it's asked to do.
type madeUpApp struct {
	started, shown int
	failure        error
}

func (a *madeUpApp) Start(context.Context) error { a.started++; return a.failure }
func (a *madeUpApp) Show(context.Context)        { a.shown++ }

// runnerSaying gives each request the next messages, in which $ID is its own ID.
func runnerSaying(t *testing.T, turns ...[]string) (command Command, asked func() []string) {
	t.Helper()
	folder, err := os.MkdirTemp("/tmp", "transom")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.RemoveAll(folder) })
	socket := filepath.Join(folder, "runner.sock")
	listener, err := (&net.ListenConfig{}).Listen(t.Context(), "unix", socket)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = listener.Close() })
	requests := make(chan string, 10)
	turns = append([][]string{{`{"jsonrpc":"2.0","id":$ID,"result":` + greeting + `}`}}, turns...)
	go func() {
		defer close(requests)
		conn, err := listener.Accept()
		if err != nil {
			return
		}
		defer func() { _ = conn.Close() }()
		for turn := 0; ; turn++ {
			body, err := protocol.ReadMessage(conn, protocol.MaxMessageSize)
			if err != nil {
				return
			}
			request, err := protocol.DecodeEnvelope(body)
			if err != nil || request.ID == nil || turn >= len(turns) {
				return
			}
			if turn > 0 {
				requests <- string(request.Params)
			}
			for _, message := range turns[turn] {
				framed := strings.ReplaceAll(message, "$ID", fmt.Sprint(*request.ID))
				if protocol.WriteMessage(conn, []byte(framed)) != nil {
					return
				}
			}
		}
	}()
	command = Command{Socket: socket, Client: self, Terminal: Console{Input: os.Stdin, Output: &strings.Builder{}}}
	return command, func() []string {
		var all []string
		for request := range requests {
			all = append(all, request)
		}
		return all
	}
}

const (
	noApp = `{"jsonrpc":"2.0","id":$ID,"error":{"code":1013,"message":"No app is connected."}}`
	taken = `{"jsonrpc":"2.0","id":$ID,"result":{}}`
)

func takenAs(id string) string {
	return `{"jsonrpc":"2.0","id":$ID,"result":{"requestId":"` + id + `"}}`
}

func closed(id, more string) string {
	return `{"jsonrpc":"2.0","method":"open/closed","params":{"requestId":"` + id + `"` + more + `}}`
}

func aFile(t *testing.T, name string) string {
	t.Helper()
	path := filepath.Join(t.TempDir(), name)
	if err := os.WriteFile(path, []byte("text\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	return path
}

func TestOpenStartsTheAppWhenThereIsNone(t *testing.T) {
	// Arrange
	command, asked := runnerSaying(t, []string{noApp}, []string{taken})
	app, file := &madeUpApp{}, aFile(t, "a.php")

	// Act
	err := command.Open(t.Context(), app, Opening{Arguments: []string{file + ":42:7"}})

	// Assert
	requests := asked()
	if err != nil || app.started != 1 || app.shown != 1 || len(requests) != 2 {
		t.Fatalf("got %v, %+v, %q", err, app, requests)
	}
	want := `{"path":"` + file + `","line":42,"column":7`
	if requests[0] != want+"}" || requests[1] != want+`,"waitForApp":true}` {
		t.Errorf("asked for %q", requests)
	}
}

func TestOpenSaysWhenTheAppCannotBeStarted(t *testing.T) {
	command, _ := runnerSaying(t, []string{noApp})
	app := &madeUpApp{failure: errNoApp}
	if err := command.Open(t.Context(), app, Opening{Arguments: []string{aFile(t, "a.php")}}); !errors.Is(err, errNoApp) || app.shown != 0 {
		t.Errorf("got %v, %+v", err, app)
	}
}

func TestOpenWaitsForEveryFileToBeClosed(t *testing.T) {
	// Arrange
	// The first is closed before the second has been taken.
	command, _ := runnerSaying(t, []string{takenAs("o_1")}, []string{closed("o_1", ""), takenAs("o_2"), closed("o_2", "")})

	// Act
	err := command.Open(t.Context(), &madeUpApp{}, Opening{Arguments: []string{aFile(t, "a"), aFile(t, "b")}, UntilClosed: true})

	// Assert
	if err != nil {
		t.Error(err)
	}
}

func TestOpenFailsWhenTheAppQuitsFirst(t *testing.T) {
	command, _ := runnerSaying(t, []string{takenAs("o_1"), closed("o_1", `,"lost":true`)})
	err := command.Open(t.Context(), &madeUpApp{}, Opening{Arguments: []string{aFile(t, "a")}, UntilClosed: true})
	if err == nil || !strings.Contains(err.Error(), "quit before") {
		t.Errorf("got %v", err)
	}
}

func TestOpenAsksForNothingWhenOneFileIsMissing(t *testing.T) {
	command, asked := runnerSaying(t, []string{taken})
	err := command.Open(t.Context(), &madeUpApp{}, Opening{Arguments: []string{aFile(t, "a"), "/nowhere/b.php"}})
	if err == nil {
		t.Error("a missing file was opened")
	}
	// The runner was never reached, so it's still waiting for someone.
	other, dialed := (&net.Dialer{}).DialContext(t.Context(), "unix", command.Socket)
	if dialed != nil {
		t.Fatal(dialed)
	}
	_ = other.Close()
	if requests := asked(); len(requests) != 0 {
		t.Errorf("asked for %q", requests)
	}
}

func TestWhatAnArgumentNames(t *testing.T) {
	folder := t.TempDir()
	t.Chdir(folder)
	whole, err := os.Getwd()
	if err != nil {
		t.Fatal(err)
	}
	for _, name := range []string{"a.php", "b.php:3", "日本 語.txt"} {
		if err := os.WriteFile(name, nil, 0o600); err != nil {
			t.Fatal(err)
		}
	}
	if err := os.Mkdir("src", 0o700); err != nil {
		t.Fatal(err)
	}
	at := func(name string, line, column int64) protocol.OpenRequest {
		return protocol.OpenRequest{Path: filepath.Join(whole, name), Line: line, Column: column}
	}
	tests := map[string]*protocol.OpenRequest{
		"a.php":         ptr(at("a.php", 0, 0)),
		"./a.php":       ptr(at("a.php", 0, 0)),
		"src/../a.php":  ptr(at("a.php", 0, 0)),
		"a.php:42":      ptr(at("a.php", 42, 0)),
		"a.php:42:":     ptr(at("a.php", 42, 0)),
		"a.php:42:7":    ptr(at("a.php", 42, 7)),
		"b.php:3":       ptr(at("b.php:3", 0, 0)),
		"b.php:3:9":     ptr(at("b.php:3", 9, 0)),
		"日本 語.txt:2":    ptr(at("日本 語.txt", 2, 0)),
		"src":           ptr(at("src", 0, 0)),
		"src/:4":        ptr(at("src", 0, 0)),
		"a.php:0":       nil,
		"a.php:x":       nil,
		"gone.php":      nil,
		"gone.php:4":    nil,
		"a.php/b":       nil,
		"a.php:1:2:3:4": nil,
		"":              nil,
	}
	for argument, want := range tests {
		t.Run(argument, func(t *testing.T) {
			got, err := requestFor(argument, false)
			if want == nil {
				if err == nil {
					t.Errorf("got %+v", got)
				}
				return
			}
			if err != nil || got != *want {
				t.Errorf("got %+v, %v", got, err)
			}
		})
	}
}

func ptr(request protocol.OpenRequest) *protocol.OpenRequest { return &request }

func TestTheAppIsTheOneAroundTheCommand(t *testing.T) {
	tests := map[string]string{
		"/Applications/Transom.app/Contents/Helpers/transom": "/Applications/Transom.app",
		"/usr/local/bin/transom":                             "",
		"/home/sam/Contents/Helpers/transom":                 "",
	}
	for command, want := range tests {
		if got := appAround(command); got != want {
			t.Errorf("%s is in %q", command, got)
		}
	}
}
