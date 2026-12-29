// Command transom is Transom's runner, and the command that talks to it.
package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"os/signal"
	"slices"
	"syscall"

	"github.com/tjdraper/transom/Runner/internal/command"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/secrets"
	"github.com/tjdraper/transom/Runner/internal/service"
)

// version is set when a release is built.
var version = "dev"

const usage = `Usage: transom <command>

  status                     say whether the runner is running, and how it's set up
  status <runner>            the same, for a runner this computer is paired with
  listen                     say which addresses the runner listens on
  listen <address>...        listen on these instead, such as 100.64.0.2 or 100.64.0.2:4600
  listen none                let only this computer reach the runner
  pair                       show a code for a new device to pair with this computer's runner
  pair <code>                pair this computer with another's runner
  devices                    list the devices paired with this computer's runner
  devices revoke <device>    take a device's access away
  runners                    list the runners this computer is paired with
  runners forget <runner>    remove one from that list
  runner                     be the runner, until stopped
  runner install             run the runner in the background from now on, on Linux
  runner uninstall           stop doing that
  runner password            change the pairing password, on Linux
  version                    print the version of transom, and of the protocol it speaks
  help                       print this
`

const (
	installed = "The runner is running, and starts by itself from now on. To use it from another device, choose an address with " +
		"`transom listen`, and then run `transom pair`.\n"
	uninstalled = "The runner is stopped, and won't start again. Its paired devices and unsaved edits are still in " +
		"~/.local/state/transom.\n"
)

// interrupted is what a shell expects of a command that Control-C stopped.
const interrupted = 130

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	status := run(ctx, os.Args[1:], os.Stdout, os.Stderr)
	stop()
	os.Exit(status)
}

func run(ctx context.Context, arguments []string, output, errorOutput io.Writer) int {
	if len(arguments) == 0 {
		return refuse(errorOutput, usage)
	}
	terminal := command.Console{Input: os.Stdin, Output: output}
	first, rest := arguments[0], arguments[1:]
	switch {
	case first == "runner":
		return runner(ctx, rest, terminal, output, errorOutput)
	case first == "status" && len(rest) == 0:
		return status(ctx, output, errorOutput)
	case first == "listen" || first == "pair" || first == "devices" || first == "runners" || first == "status":
		return ask(ctx, arguments, terminal, output, errorOutput)
	case len(rest) > 0:
		return refuse(errorOutput, usage)
	}
	switch first {
	case "version", "--version":
		return write(output, fmt.Sprintf("transom %s (protocol %d)\n", version, protocol.Current.Version))
	case "help", "--help", "-h":
		return write(output, usage)
	default:
		return refuse(errorOutput, fmt.Sprintf("transom: no command named %q\n\n%s", first, usage))
	}
}

func runner(ctx context.Context, arguments []string, terminal command.Console, output, errorOutput io.Writer) int {
	switch {
	case len(arguments) == 0:
		return beRunner(ctx, errorOutput)
	case slices.Equal(arguments, []string{"install"}):
		return report(service.Install(ctx, terminal), installed, output, errorOutput)
	case slices.Equal(arguments, []string{"uninstall"}):
		return report(service.Uninstall(ctx), uninstalled, output, errorOutput)
	case slices.Equal(arguments, []string{"password"}):
		return ask(ctx, []string{"password"}, terminal, output, errorOutput)
	default:
		return refuse(errorOutput, usage)
	}
}

// ask is for what's asked of a runner.
func ask(ctx context.Context, arguments []string, terminal command.Console, output, errorOutput io.Writer) int {
	folder, err := service.DataFolder()
	if err != nil {
		return report(err, "", output, errorOutput)
	}
	own, err := service.CommandFolder()
	if err != nil {
		return report(err, "", output, errorOutput)
	}
	transom := command.Command{
		Socket: service.SocketPath(folder), Client: self(), Terminal: terminal, Name: service.ComputerName(),
		Folder: own, Secrets: secrets.For(own),
	}
	var text, named string
	first, rest := arguments[0], arguments[1:]
	if len(rest) > 0 {
		named = rest[len(rest)-1]
	}
	switch {
	case first == "password":
		text, err = transom.ChangePassword(ctx)
	case first == "status" && len(rest) == 1:
		text, err = transom.StatusOf(ctx, named)
	case first == "listen" && len(rest) == 0:
		text, err = transom.Listening(ctx)
	case first == "listen" && slices.Equal(rest, []string{"none"}):
		text, err = transom.Listen(ctx, nil)
	case first == "listen":
		text, err = transom.Listen(ctx, rest)
	case first == "pair" && len(rest) == 0:
		text, err = transom.OpenPairing(ctx)
	case first == "pair" && len(rest) == 1:
		text, err = transom.Pair(ctx, named)
	case first == "devices" && len(rest) == 0:
		text, err = transom.Devices(ctx)
	case first == "devices" && len(rest) == 2 && rest[0] == "revoke":
		text, err = transom.Revoke(ctx, named)
	case first == "runners" && len(rest) == 0:
		text, err = transom.Runners()
	case first == "runners" && len(rest) == 2 && rest[0] == "forget":
		text, err = transom.Forget(named)
	default:
		return refuse(errorOutput, usage)
	}
	return report(howToStart(err), text, output, errorOutput)
}

func self() protocol.ClientInfo {
	return protocol.ClientInfo{Kind: "command", Version: version, Platform: service.Platform}
}

func howToStart(err error) error {
	if errors.Is(err, command.ErrNotRunning) {
		return fmt.Errorf("%w. %s", err, service.HowToStart)
	}
	return err
}

func beRunner(ctx context.Context, errorOutput io.Writer) int {
	folder, err := service.DataFolder()
	if err != nil {
		return report(err, "", io.Discard, errorOutput)
	}
	log := service.NewLogger()
	if err := service.Run(ctx, service.Options{DataFolder: folder, Version: version, Log: log, Secrets: secrets.For(folder)}); err != nil {
		log.Error("the runner couldn't go on", "error", err)
		return 1
	}
	return 0
}

func status(ctx context.Context, output, errorOutput io.Writer) int {
	folder, err := service.DataFolder()
	if err != nil {
		return report(err, "", output, errorOutput)
	}
	text, err := command.Status(ctx, service.SocketPath(folder), self())
	return report(howToStart(err), text, output, errorOutput)
}

func report(err error, text string, output, errorOutput io.Writer) int {
	if errors.Is(err, context.Canceled) {
		return interrupted
	}
	if err != nil {
		write(errorOutput, fmt.Sprintf("transom: %v\n", err))
		return 1
	}
	return write(output, text)
}

func write(output io.Writer, text string) int {
	if _, err := io.WriteString(output, text); err != nil {
		return 1
	}
	return 0
}

func refuse(errorOutput io.Writer, text string) int {
	write(errorOutput, text)
	return 2
}
