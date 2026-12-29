package command

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

const (
	confirmsWithin = 3 * time.Minute
	triesAtMost    = 3
)

// OpenPairing shows a code for a new device to pair with this computer's runner, and waits for it.
func (c Command) OpenPairing(ctx context.Context) (string, error) {
	runner, err := c.local(ctx)
	if err != nil {
		return "", err
	}
	defer runner.close()
	opened, err := c.openPairing(ctx, runner)
	if err != nil {
		return "", explained(err)
	}
	columns, rows := c.Terminal.Size()
	c.Terminal.Say(fmt.Sprintf("Paste this code into Transom on the new device, or give it to `transom pair` there. "+
		"It works once, until %s.\n\n%s\n\n%sWaiting for the device…\n",
		opened.ExpiresAt.Local().Format("15:04"), opened.Code, qrCode(opened.Code, columns, rows)))

	waiting, cancel := context.WithDeadline(ctx, opened.ExpiresAt)
	defer cancel()
	var completed protocol.PairingCompleted
	if err := runner.hear(waiting, "pairing/completed", &completed); err != nil {
		if waiting.Err() != nil && ctx.Err() == nil {
			return "", errors.New("the code expired before a device used it")
		}
		return "", err
	}
	return fmt.Sprintf("%s is paired.\n", plain(completed.Device.Name)), nil
}

func (c Command) openPairing(ctx context.Context, runner *conversation) (protocol.OpenPairingResult, error) {
	ctx, cancel := context.WithTimeout(ctx, confirmsWithin)
	defer cancel()
	var opened protocol.OpenPairingResult
	var status protocol.Status
	if err := runner.ask(ctx, "runner/status", protocol.Empty{}, &status); err != nil {
		return opened, err
	}
	if !hasListening(status.Listeners) {
		return opened, errors.New("no device could reach this computer's runner yet. Choose an address with `transom listen`")
	}
	if !c.Terminal.IsInteractive() {
		return opened, protocol.NeedsPerson()
	}
	for try := 1; ; try++ {
		presence, err := c.presence(ctx, status.Presence)
		if err != nil {
			return opened, err
		}
		err = runner.ask(ctx, "pairing/open", protocol.OpenPairing{Presence: presence, ByPerson: true}, &opened)
		var refusal *protocol.Error
		isRefused := errors.As(err, &refusal)
		if isRefused && refusal.Code == protocol.CodeNotFound {
			return opened, errors.New("this computer has no pairing password yet. Choose one with `transom runner install`")
		}
		isWrong := isRefused && refusal.Code == protocol.CodePresenceFailed && status.Presence != "system"
		if !isWrong || try == triesAtMost {
			return opened, err
		}
		c.Terminal.Say("That's the wrong password.\n")
	}
}

func hasListening(listeners []protocol.Listener) bool {
	for _, listener := range listeners {
		if listener.State == "listening" {
			return true
		}
	}
	return false
}

func (c Command) presence(ctx context.Context, kind string) (protocol.Presence, error) {
	var prompt string
	switch kind {
	case "system":
		c.Terminal.Say("Confirm it's you on this Mac's own screen.\n")
		return protocol.Presence{Kind: kind}, nil
	case "accountPassword":
		prompt = "Your account's password: "
	case "pairingPassword":
		prompt = "This computer's pairing password: "
	default:
		return protocol.Presence{}, errUpdateCommand
	}
	password, err := c.Terminal.ReadPassword(ctx, prompt)
	if err != nil {
		return protocol.Presence{}, fmt.Errorf("reading the password: %w", err)
	}
	return protocol.Presence{Kind: kind, Password: password}, nil
}

// ChangePassword changes this computer's pairing password.
func (c Command) ChangePassword(ctx context.Context) (string, error) {
	if !c.Terminal.IsInteractive() {
		return "", explained(protocol.NeedsPerson())
	}
	var typed [3]string
	for i, prompt := range []string{"The old pairing password: ", "The new one: ", "The new one again: "} {
		var err error
		if typed[i], err = c.Terminal.ReadPassword(ctx, prompt); err != nil {
			return "", fmt.Errorf("reading the password: %w", err)
		}
	}
	if typed[1] != typed[2] {
		return "", errors.New("the new ones weren't the same")
	}
	var done protocol.Empty
	if err := c.ask(ctx, "pairing/setPassword", protocol.SetPairingPassword{Old: typed[0], New: typed[1]}, &done); err != nil {
		var refusal *protocol.Error
		switch {
		case !errors.As(err, &refusal):
		case refusal.Code == protocol.CodeInvalidParams:
			return "", errors.New("the new password is too short or too long")
		case refusal.Code == protocol.CodeNotFound:
			return "", errors.New("this computer has no pairing password to change")
		case refusal.Code == protocol.CodePresenceFailed:
			return "", errors.New("that isn't the old pairing password")
		}
		return "", err
	}
	return "The pairing password is changed.\n", nil
}
