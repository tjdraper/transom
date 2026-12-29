package presence

import (
	"os"
	"path/filepath"
	"testing"
)

func program(t *testing.T, script string) []string {
	t.Helper()
	path := filepath.Join(t.TempDir(), "program")
	if err := os.WriteFile(path, []byte("#!/bin/sh\n"+script), 0o700); err != nil { //nolint:gosec // G306: it has to run.
		t.Fatal(err)
	}
	return []string{"/nowhere/program", path}
}

func TestWhetherTheAccountHasAPassword(t *testing.T) {
	tests := map[string]struct {
		says string
		want Known
	}{
		"a password":     {"echo sam P 2026-09-02 -1 -1 -1 -1", HasPassword},
		"on Red Hat":     {"echo sam PS 2026-09-02 -1 -1 -1 -1", HasPassword},
		"locked":         {"echo sam L 2026-09-02 -1 -1 -1 -1", HasNone},
		"none":           {"echo sam NP 2026-09-02 -1 -1 -1 -1", HasNone},
		"it won't say":   {"echo Only root can do that.; exit 1", Unknown},
		"something else": {"echo hello", Unknown},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			account := linuxAccount{checkers: program(t, ""), tellers: program(t, test.says)}
			if got := account.Password(t.Context()); got != test.want {
				t.Errorf("got %v, want %v", got, test.want)
			}
		})
	}
	t.Run("nothing can check it", func(t *testing.T) {
		account := linuxAccount{tellers: program(t, "echo sam P")}
		if got := account.Password(t.Context()); got != HasNone {
			t.Errorf("got %v", got)
		}
	})
}

func TestOnlyUnixChkpwdsYesIsAYes(t *testing.T) {
	// It reads up to the zero byte, as the real one does.
	reads := `[ "$2" = nonull ] || exit 4; [ "$(tr '\0' '\n')" = "made-up password" ] || exit 7`
	tests := map[string]struct {
		script, password string
		want, fails      bool
	}{
		"the right one":  {reads, "made-up password", true, false},
		"a wrong one":    {reads, "wrong", false, false},
		"an empty one":   {"exit 0", "", false, false},
		"with a zero":    {"exit 0", "a\x00b", false, false},
		"another status": {"exit 9", "made-up password", false, true},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			got, err := linuxAccount{checkers: program(t, test.script)}.Check(t.Context(), test.password)
			if got != test.want || (err != nil) != test.fails {
				t.Errorf("got %v, %v", got, err)
			}
		})
	}
}
