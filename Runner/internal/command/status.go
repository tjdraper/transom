package command

import (
	"context"
	"fmt"
	"strings"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// Status asks the runner at socket how it's set up, and describes it.
func Status(ctx context.Context, socket string, self protocol.ClientInfo) (string, error) {
	ctx, cancel := context.WithTimeout(ctx, answersWithin)
	defer cancel()
	runner, err := converseLocally(ctx, socket, self, false)
	if err != nil {
		return "", err
	}
	defer runner.close()
	var status protocol.Status
	if err := runner.ask(ctx, "runner/status", protocol.Empty{}, &status); err != nil {
		return "", err
	}
	return describe(status), nil
}

// StatusOf is Status, for a runner this computer is paired with.
func (c Command) StatusOf(ctx context.Context, name string) (string, error) {
	ctx, cancel := context.WithTimeout(ctx, reachedWithin)
	defer cancel()
	runner, err := c.reach(ctx, name)
	if err != nil {
		return "", err
	}
	defer runner.close()
	var status protocol.Status
	if err := runner.ask(ctx, "runner/status", protocol.Empty{}, &status); err != nil {
		return "", refusedHere(err)
	}
	return describe(status), nil
}

func describe(status protocol.Status) string {
	var text strings.Builder
	_, _ = fmt.Fprintf(&text, "The runner is running on %s, version %s.\n", plain(status.Runner.Name), plain(status.Runner.Version))
	text.WriteString(describeListeners(status.Listeners))
	return text.String()
}

func describeListeners(listeners []protocol.Listener) string {
	if len(listeners) == 0 {
		return "Only this computer can reach it.\n"
	}
	var text strings.Builder
	for _, listener := range listeners {
		line := fmt.Sprintf("%s  %s  %s", plain(listener.Address), plain(listener.State), plain(listener.Reason))
		text.WriteString(strings.TrimRight(line, " ") + "\n")
	}
	return text.String()
}
