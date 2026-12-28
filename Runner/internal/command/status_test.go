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
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

var self = protocol.ClientInfo{Kind: "command", Version: "1.0", Platform: "linux"}

// runnerAnswering is a socket that gives its first connection these results, one for each request.
func runnerAnswering(t *testing.T, answers ...string) string {
	t.Helper()
	// A test's own temporary folder has too long a path for a socket on a Mac.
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
	go func() {
		conn, err := listener.Accept()
		if err != nil {
			return
		}
		defer func() { _ = conn.Close() }()
		for _, answer := range answers {
			body, err := protocol.ReadMessage(conn, protocol.MaxMessageSize)
			if err != nil {
				return
			}
			request, err := protocol.DecodeEnvelope(body)
			if err != nil || request.ID == nil {
				return
			}
			framed := fmt.Sprintf(`{"jsonrpc":"2.0","id":%d,"result":%s}`, *request.ID, answer)
			if protocol.WriteMessage(conn, []byte(framed)) != nil {
				return
			}
		}
		// Holds the connection open until the other side leaves.
		_, _ = conn.Read(make([]byte, 1<<10))
		_, _ = conn.Read(make([]byte, 1<<10))
	}()
	return socket
}

const greeting = `{"protocol":{"version":1,"oldest":1},"features":[],"signedIn":true}`

func TestStatusDescribesTheRunner(t *testing.T) {
	// Arrange
	socket := runnerAnswering(t, greeting, `{"runner":{"name":"Desk","version":"1.0"},`+
		`"listeners":[{"address":"10.0.0.9:4600","state":"failed","reason":"This computer doesn't have that address."}]}`)

	// Act
	text, err := Status(t.Context(), socket, self)

	// Assert
	want := "The runner is running on Desk, version 1.0.\n10.0.0.9:4600  failed  This computer doesn't have that address.\n"
	if err != nil || text != want {
		t.Errorf("got %q, %v", text, err)
	}
}

func TestStatusSaysWhichSideToUpdate(t *testing.T) {
	tests := map[string]struct {
		versions string
		want     error
	}{
		"an older command": {`{"version":9,"oldest":8}`, errUpdateCommand},
		"an older runner":  {`{"version":0,"oldest":0}`, errUpdateRunner},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			// Arrange
			socket := runnerAnswering(t, strings.Replace(greeting, `{"version":1,"oldest":1}`, test.versions, 1))

			// Act
			_, err := Status(t.Context(), socket, self)

			// Assert
			if !errors.Is(err, test.want) {
				t.Errorf("got %v", err)
			}
		})
	}
}

func TestStatusDoesNotWaitForeverForARunnerThatIsStuck(t *testing.T) {
	// Arrange
	socket := runnerAnswering(t)
	ctx, cancel := context.WithTimeout(t.Context(), 50*time.Millisecond)
	defer cancel()

	// Act
	_, err := Status(ctx, socket, self)

	// Assert
	if err == nil || !strings.Contains(err.Error(), "didn't answer") {
		t.Errorf("got %v", err)
	}
}

func TestStatusSaysWhenNothingIsRunning(t *testing.T) {
	// Act
	_, err := Status(t.Context(), filepath.Join(t.TempDir(), "runner.sock"), self)

	// Assert
	if !errors.Is(err, ErrNotRunning) {
		t.Errorf("got %v", err)
	}
}
