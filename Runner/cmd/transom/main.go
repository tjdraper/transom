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
	"github.com/tjdraper/transom/Runner/internal/service"
)

// version is set when a release is built.
var version = "dev"

const usage = `Usage: transom <command>

  status             say whether the runner is running, and how it's set up
  runner             be the runner, until stopped
  runner install     run the runner in the background from now on, on Linux
  runner uninstall   stop doing that
  version            print the version of transom, and of the protocol it speaks
  help               print this
`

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
	switch {
	case slices.Equal(arguments, []string{"status"}):
		return status(ctx, output, errorOutput)
	case slices.Equal(arguments, []string{"runner"}):
		return beRunner(ctx, errorOutput)
	case slices.Equal(arguments, []string{"runner", "install"}):
		return report(service.Install(ctx), "The runner is running, and starts by itself from now on.\n", output, errorOutput)
	case slices.Equal(arguments, []string{"runner", "uninstall"}):
		return report(service.Uninstall(ctx), "The runner is stopped, and won't start again.\n", output, errorOutput)
	case len(arguments) > 1:
		return refuse(errorOutput, usage)
	}
	switch arguments[0] {
	case "version", "--version":
		return write(output, fmt.Sprintf("transom %s (protocol %d)\n", version, protocol.Current.Version))
	case "help", "--help", "-h":
		return write(output, usage)
	default:
		return refuse(errorOutput, fmt.Sprintf("transom: no command named %q\n\n%s", arguments[0], usage))
	}
}

func beRunner(ctx context.Context, errorOutput io.Writer) int {
	folder, err := service.DataFolder()
	if err != nil {
		return report(err, "", io.Discard, errorOutput)
	}
	log := service.NewLogger()
	if err := service.Run(ctx, service.Options{DataFolder: folder, Version: version, Log: log}); err != nil {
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
	text, err := command.Status(ctx, service.SocketPath(folder), protocol.ClientInfo{
		Kind: "command", Version: version, Platform: service.Platform,
	})
	if errors.Is(err, command.ErrNotRunning) {
		err = fmt.Errorf("%w. %s", err, service.HowToStart)
	}
	return report(err, text, output, errorOutput)
}

func report(err error, text string, output, errorOutput io.Writer) int {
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
