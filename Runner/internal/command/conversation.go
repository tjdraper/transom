package command

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net"

	"github.com/tjdraper/transom/Runner/internal/client"
	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// conversation is a connection to a runner, on which one thing is asked at a time.
type conversation struct {
	conn    net.Conn
	session *client.Session
	// heard are notifications that nothing has waited for yet.
	heard []protocol.Envelope
}

var (
	errNoAnswer = errors.New("the runner didn't answer")
	errRevoked  = errors.New("the runner revoked this computer")
	errStopping = errors.New("the runner stopped")
)

func converseLocally(ctx context.Context, socket string, self protocol.ClientInfo, isInteractive bool) (*conversation, error) {
	conn, err := (&net.Dialer{}).DialContext(ctx, "unix", socket)
	if err != nil {
		return nil, ErrNotRunning
	}
	return converse(conn, client.Options{Client: self, Interactive: isInteractive}), nil
}

func converse(conn net.Conn, options client.Options) *conversation {
	session := client.NewSession(options, nil)
	session.Connected()
	return &conversation{conn: conn, session: session}
}

func (c *conversation) close() {
	_ = c.conn.Close()
}

// ask makes a request, and decodes its answer into result.
func (c *conversation) ask(ctx context.Context, method string, params, result any) error {
	id, err := c.session.Request(method, params)
	if err != nil {
		return fmt.Errorf("asking the runner: %w", err)
	}
	answer, err := c.await(ctx, func(envelope protocol.Envelope) bool { return envelope.ID != nil && *envelope.ID == id })
	if err != nil {
		return err
	}
	if answer.IsRefused() {
		return fmt.Errorf("the runner refused: %w", answer.Error)
	}
	if err := json.Unmarshal(answer.Result, result); err != nil {
		return fmt.Errorf("reading the runner's answer: %w", err)
	}
	return nil
}

// hear waits for a notification.
func (c *conversation) hear(ctx context.Context, method string, params any) error {
	isWanted := func(envelope protocol.Envelope) bool { return envelope.ID == nil && envelope.Method == method }
	for i, envelope := range c.heard {
		if isWanted(envelope) {
			c.heard = append(c.heard[:i], c.heard[i+1:]...)
			return decode(envelope, params)
		}
	}
	envelope, err := c.await(ctx, isWanted)
	if err != nil {
		return err
	}
	return decode(envelope, params)
}

func decode(notification protocol.Envelope, params any) error {
	if err := json.Unmarshal(notification.Params, params); err != nil {
		return fmt.Errorf("reading what the runner said: %w", err)
	}
	return nil
}

// await sends what's due and takes what arrives, until a message is the wanted one.
func (c *conversation) await(ctx context.Context, isWanted func(protocol.Envelope) bool) (protocol.Envelope, error) {
	defer context.AfterFunc(ctx, c.close)()
	for {
		if err := c.sendDue(); err != nil {
			return protocol.Envelope{}, failure(ctx, err)
		}
		switch c.session.Agreement() {
		case protocol.UpdateRunner:
			return protocol.Envelope{}, errUpdateRunner
		case protocol.UpdateApp:
			return protocol.Envelope{}, errUpdateCommand
		case protocol.Compatible:
		}
		var found *protocol.Envelope
		for _, envelope := range c.session.Received() {
			switch {
			case found == nil && isWanted(envelope):
				found = &envelope
			case envelope.Method == "connection/closing":
				return protocol.Envelope{}, whyClosing(envelope)
			case envelope.ID == nil:
				c.heard = append(c.heard, envelope)
			}
		}
		if found != nil {
			return *found, nil
		}
		if err := c.receive(); err != nil {
			return protocol.Envelope{}, failure(ctx, err)
		}
	}
}

func whyClosing(envelope protocol.Envelope) error {
	var closing protocol.Closing
	if json.Unmarshal(envelope.Params, &closing) == nil && closing.Reason == "revoked" {
		return errRevoked
	}
	return errStopping
}

func failure(ctx context.Context, err error) error {
	if errors.Is(ctx.Err(), context.Canceled) {
		return context.Canceled
	}
	if ctx.Err() != nil {
		return errNoAnswer
	}
	return err
}

func (c *conversation) sendDue() error {
	for {
		envelope, due, err := c.session.Next()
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
		if err := protocol.WriteMessage(c.conn, body); err != nil {
			return fmt.Errorf("asking the runner: %w", err)
		}
	}
}

func (c *conversation) receive() error {
	body, err := protocol.ReadMessage(c.conn, protocol.MaxMessageSize)
	if err != nil {
		return fmt.Errorf("waiting for the runner: %w", err)
	}
	envelope, err := protocol.DecodeEnvelope(body)
	if err != nil {
		return fmt.Errorf("reading the runner's answer: %w", err)
	}
	if err := c.session.Receive(envelope); err != nil {
		return fmt.Errorf("reading the runner's answer: %w", err)
	}
	return nil
}
