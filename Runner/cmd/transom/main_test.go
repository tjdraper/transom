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
		"version":                   {[]string{"version"}, 0, "transom dev (protocol 1)\n", ""},
		"help":                      {[]string{"help"}, 0, usage, ""},
		"nothing":                   {nil, 2, "", usage},
		"an unknown command":        {[]string{"terminal"}, 2, "", "transom: no command named \"terminal\"\n\n" + usage},
		"an unknown runner command": {[]string{"runner", "sideways"}, 2, "", usage},
		"two pairing codes":         {[]string{"pair", "one", "two"}, 2, "", usage},
		"no device to revoke":       {[]string{"devices", "revoke"}, 2, "", usage},
		"no runner to forget":       {[]string{"runners", "forget"}, 2, "", usage},
		"half a pairing code":       {[]string{"pair", "transom-pair-1.e30"}, 1, "", "transom: that isn't a whole pairing code\n"},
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
