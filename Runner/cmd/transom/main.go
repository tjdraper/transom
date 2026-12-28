// Command transom is Transom's runner, and the command that talks to it.
package main

import (
	"fmt"
	"io"
	"os"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// version is set when a release is built.
var version = "dev"

const usage = `Usage: transom <command>

  version   print the version of transom, and of the protocol it speaks
  help      print this
`

func main() {
	os.Exit(run(os.Args[1:], os.Stdout, os.Stderr))
}

func run(arguments []string, output, errors io.Writer) int {
	if len(arguments) != 1 {
		return refuse(errors, usage)
	}
	switch arguments[0] {
	case "version", "--version":
		return write(output, fmt.Sprintf("transom %s (protocol %d)\n", version, protocol.Current.Version))
	case "help", "--help", "-h":
		return write(output, usage)
	default:
		return refuse(errors, fmt.Sprintf("transom: no command named %q\n\n%s", arguments[0], usage))
	}
}

func write(output io.Writer, text string) int {
	if _, err := io.WriteString(output, text); err != nil {
		return 1
	}
	return 0
}

func refuse(errors io.Writer, text string) int {
	write(errors, text)
	return 2
}
