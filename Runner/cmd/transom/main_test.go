package main

import (
	"strings"
	"testing"
)

func TestRun(t *testing.T) {
	tests := map[string]struct {
		arguments []string
		status    int
		output    string
		errors    string
	}{
		"version":                    {[]string{"version"}, 0, "transom dev (protocol 1)\n", ""},
		"help":                       {[]string{"help"}, 0, usage, ""},
		"nothing":                    {nil, 2, "", usage},
		"an unknown command":         {[]string{"terminal"}, 1, "", "transom: there's no file, folder, or command named \"terminal\"\n"},
		"an unknown option":          {[]string{"--sideways", "main.go"}, 2, "", "transom: no option named \"--sideways\"\n\n" + usage},
		"nothing to wait for":        {[]string{"--wait"}, 2, "", usage},
		"a folder to wait for":       {[]string{"-w", "."}, 1, "", "transom: \".\" is a folder, and only a file can be waited for\n"},
		"an option's name as a file": {[]string{"--", "--wait"}, 1, "", "transom: there's no file, folder, or command named \"--wait\"\n"},
		"too much after a command":   {[]string{"version", "main.go"}, 2, "", usage},
		"an unknown runner command":  {[]string{"runner", "sideways"}, 2, "", usage},
		"two pairing codes":          {[]string{"pair", "one", "two"}, 2, "", usage},
		"no device to revoke":        {[]string{"devices", "revoke"}, 2, "", usage},
		"no runner to forget":        {[]string{"runners", "forget"}, 2, "", usage},
		"an unknown update":          {[]string{"update", "sideways"}, 2, "", usage},
		"half a pairing code":        {[]string{"pair", "transom-pair-1.e30"}, 1, "", "transom: that isn't a whole pairing code\n"},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			var output, errors strings.Builder
			status := run(t.Context(), test.arguments, &output, &errors)
			if status != test.status || output.String() != test.output || errors.String() != test.errors {
				t.Errorf("got %d, %q, %q", status, output.String(), errors.String())
			}
		})
	}
}
