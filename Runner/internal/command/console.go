package command

import (
	"context"
	"errors"
	"io"
	"os"

	"golang.org/x/term"
)

// Console is a real terminal, or whatever stands in for one in a script.
type Console struct {
	Input  *os.File
	Output io.Writer
}

// IsInteractive reports whether someone is typing.
func (c Console) IsInteractive() bool {
	return term.IsTerminal(int(c.Input.Fd())) //nolint:gosec // G115: a file descriptor fits in an int.
}

// Say writes text.
func (c Console) Say(text string) {
	_, _ = io.WriteString(c.Output, text)
}

// Size is the size of the terminal text is written to.
func (c Console) Size() (columns, rows int) {
	file, ok := c.Output.(*os.File)
	if !ok {
		return 0, 0
	}
	columns, rows, err := term.GetSize(int(file.Fd())) //nolint:gosec // G115: a file descriptor fits in an int.
	if err != nil {
		return 0, 0
	}
	return columns, rows
}

// ReadPassword doesn't show what's typed.
func (c Console) ReadPassword(ctx context.Context, prompt string) (string, error) {
	terminal := int(c.Input.Fd()) //nolint:gosec // G115: a file descriptor fits in an int.
	before, err := term.GetState(terminal)
	if err != nil {
		return "", errors.New("there's no terminal to ask at")
	}
	c.Say(prompt)
	defer c.Say("\n")
	type line struct {
		text []byte
		err  error
	}
	typed := make(chan line, 1)
	go func() {
		text, err := term.ReadPassword(terminal)
		typed <- line{text: text, err: err}
	}()
	select {
	case line := <-typed:
		return string(line.text), line.err //nolint:wrapcheck // The caller says what failed.
	case <-ctx.Done():
		// The read goes on until the command ends, and would leave the terminal not showing what's typed.
		_ = term.Restore(terminal, before)
		return "", ctx.Err() //nolint:wrapcheck // The same.
	}
}
