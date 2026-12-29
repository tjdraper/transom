// Package command is what the transom command does as a client of a runner.
package command

import (
	"context"
	"errors"
	"strings"
	"time"
	"unicode"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/secrets"
)

// answersWithin is how long a running runner can take to answer.
const answersWithin = 5 * time.Second

var (
	// ErrNotRunning is returned when nothing answers at the runner's socket.
	ErrNotRunning = errors.New("the runner isn't running")

	errUpdateRunner  = errors.New("the runner is too old for this command. Update the runner")
	errUpdateCommand = errors.New("this command is too old for the runner. Update the command")
)

// Terminal is where someone runs the command.
type Terminal interface {
	IsInteractive() bool
	ReadPassword(ctx context.Context, prompt string) (string, error)
	Say(text string)
	// Size is zero for what isn't a terminal, such as a file.
	Size() (columns, rows int)
}

// Command is the transom command, on this computer's runner and the ones it's paired with.
type Command struct {
	Socket   string
	Client   protocol.ClientInfo
	Terminal Terminal
	// Name is what this computer calls itself when it pairs.
	Name string
	// Folder is where the runners it's paired with are kept, and Secrets is where its keys for them are.
	Folder  string
	Secrets secrets.Store
}

// local starts a conversation with this computer's runner.
func (c Command) local(ctx context.Context) (*conversation, error) {
	return converseLocally(ctx, c.Socket, c.Client, c.Terminal.IsInteractive())
}

// ask makes one request of this computer's runner.
func (c Command) ask(ctx context.Context, method string, params, result any) error {
	ctx, cancel := context.WithTimeout(ctx, answersWithin)
	defer cancel()
	runner, err := c.local(ctx)
	if err != nil {
		return err
	}
	defer runner.close()
	return runner.ask(ctx, method, params, result)
}

// plain keeps text from elsewhere from controlling the terminal, or being shown out of order.
func plain(text string) string {
	return strings.Map(func(r rune) rune {
		if !unicode.IsPrint(r) {
			return unicode.ReplacementChar
		}
		return r
	}, text)
}

func explained(err error) error {
	var refusal *protocol.Error
	if errors.As(err, &refusal) && refusal.Code == protocol.CodeNeedsPerson {
		return errors.New("a person has to do this, at a terminal")
	}
	return err
}
