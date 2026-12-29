package presence

import (
	"context"
	"errors"
	"fmt"
)

// Terminal is where someone is asked for a password.
type Terminal interface {
	IsInteractive() bool
	ReadPassword(ctx context.Context, prompt string) (string, error)
	Say(text string)
}

const triesAtMost = 3

// SetUp asks for a pairing password when the account needs one and there's none yet.
func (p *Passwords) SetUp(ctx context.Context, terminal Terminal) error {
	known := p.account.Password(ctx)
	if known == HasPassword || p.HasChosen() {
		return nil
	}
	if !terminal.IsInteractive() {
		if known == HasNone {
			terminal.Say("Your account has no password that Transom can check, so pairing a device needs a pairing password. " +
				"To choose one, run `transom runner install` again at a terminal.\n")
		}
		return nil
	}
	if known == Unknown {
		given, err := terminal.ReadPassword(ctx, "Your account's password, or nothing if it has none: ")
		if err != nil {
			return fmt.Errorf("reading your password: %w", err)
		}
		if given != "" {
			isRight, err := p.account.Check(ctx, given)
			if err != nil {
				return err //nolint:wrapcheck // It says what failed.
			}
			if !isRight {
				return errors.New("that isn't your account's password")
			}
			return nil
		}
	}
	terminal.Say("Your account has no password that Transom can check. Choose one for pairing devices with this computer. " +
		"It's asked for each time you pair one.\n")
	for range triesAtMost {
		chosen, err := terminal.ReadPassword(ctx, "Pairing password: ")
		if err != nil {
			return fmt.Errorf("reading the pairing password: %w", err)
		}
		if !isFit(chosen) {
			terminal.Say(fmt.Sprintf("That can't be used: %v.\n", ErrUnfitPassword))
			continue
		}
		again, err := terminal.ReadPassword(ctx, "The same again: ")
		if err != nil {
			return fmt.Errorf("reading the pairing password: %w", err)
		}
		if again != chosen {
			terminal.Say("Those weren't the same.\n")
			continue
		}
		return p.Choose(chosen)
	}
	return errors.New("no pairing password was chosen")
}
