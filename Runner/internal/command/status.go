// Package command is what the transom command does as a client of the runner.
package command

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"strings"
	"time"

	"github.com/tjdraper/transom/Runner/internal/client"
	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// answersWithin is how long a running runner can take to answer.
const answersWithin = 5 * time.Second

var (
	// ErrNotRunning is returned when nothing answers at the runner's socket.
	ErrNotRunning = errors.New("the runner isn't running")

	errUpdateRunner  = errors.New("the runner is too old for this command. Update the runner")
	errUpdateCommand = errors.New("this command is too old for the runner. Update the command")
)

// Status asks the runner at socket how it's set up, and describes it.
func Status(ctx context.Context, socket string, self protocol.ClientInfo) (string, error) {
	ctx, cancel := context.WithTimeout(ctx, answersWithin)
	defer cancel()
	var status protocol.Status
	if err := ask(ctx, socket, self, "runner/status", protocol.Empty{}, &status); err != nil {
		return "", err
	}
	return describe(status), nil
}

func describe(status protocol.Status) string {
	var text strings.Builder
	_, _ = fmt.Fprintf(&text, "The runner is running on %s, version %s.\n", status.Runner.Name, status.Runner.Version)
	if len(status.Listeners) == 0 {
		text.WriteString("Only this computer can reach it.\n")
	}
	for _, listener := range status.Listeners {
		_, _ = fmt.Fprintf(&text, "%s  %s  %s\n", listener.Address, listener.State, listener.Reason)
	}
	return text.String()
}

// ask makes one request on a connection of its own.
func ask(ctx context.Context, socket string, self protocol.ClientInfo, method string, params, result any) error {
	conn, err := (&net.Dialer{}).DialContext(ctx, "unix", socket)
	if err != nil {
		return ErrNotRunning
	}
	defer func() { _ = conn.Close() }()
	defer context.AfterFunc(ctx, func() { _ = conn.Close() })()

	session := client.NewSession(client.Options{Client: self}, nil)
	session.Connected()
	if _, err := session.Request(method, params); err != nil {
		return fmt.Errorf("asking the runner: %w", err)
	}
	for {
		if err := sendDue(conn, session); err != nil {
			return failure(ctx, err)
		}
		switch session.Agreement() {
		case protocol.UpdateRunner:
			return errUpdateRunner
		case protocol.UpdateApp:
			return errUpdateCommand
		case protocol.Compatible:
		}
		for _, envelope := range session.Received() {
			if envelope.ID == nil {
				continue
			}
			if envelope.IsRefused() {
				return fmt.Errorf("the runner refused: %w", envelope.Error)
			}
			if err := json.Unmarshal(envelope.Result, result); err != nil {
				return fmt.Errorf("reading the runner's answer: %w", err)
			}
			return nil
		}
		if err := receive(conn, session); err != nil {
			return failure(ctx, err)
		}
	}
}

func failure(ctx context.Context, err error) error {
	if ctx.Err() != nil {
		return errors.New("the runner didn't answer")
	}
	return err
}

func sendDue(conn net.Conn, session *client.Session) error {
	for {
		envelope, due, err := session.Next()
		if err != nil {
			return fmt.Errorf("asking the runner: %w", err)
		}
		if !due {
			return nil
		}
		body, err := json.Marshal(envelope)
		if err != nil {
			return fmt.Errorf("asking the runner: %w", err)
		}
		if err := protocol.WriteMessage(conn, body); err != nil {
			return fmt.Errorf("asking the runner: %w", err)
		}
	}
}

func receive(conn net.Conn, session *client.Session) error {
	body, err := protocol.ReadMessage(conn, protocol.MaxMessageSize)
	if err != nil {
		return fmt.Errorf("waiting for the runner: %w", err)
	}
	envelope, err := protocol.DecodeEnvelope(body)
	if err != nil {
		return fmt.Errorf("reading the runner's answer: %w", err)
	}
	if err := session.Receive(envelope); err != nil {
		return fmt.Errorf("reading the runner's answer: %w", err)
	}
	return nil
}
