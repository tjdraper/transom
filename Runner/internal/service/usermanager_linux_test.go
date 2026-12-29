package service

import (
	"context"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

// script is a terminal nobody is at.
type script struct{ said strings.Builder }

func (s *script) IsInteractive() bool                                  { return false }
func (s *script) ReadPassword(context.Context, string) (string, error) { panic("nobody is there") }
func (s *script) Say(text string)                                      { s.said.WriteString(text) }

// madeUpSystemd puts a systemctl and a loginctl first on the PATH that only write down what they're
// asked, and answer with loginctl's lines of shell. It returns the home folder, and what was asked.
func madeUpSystemd(t *testing.T, loginctl string) (home string, asked func() []string) {
	t.Helper()
	folder := t.TempDir()
	home, programs, log := filepath.Join(folder, "home"), filepath.Join(folder, "bin"), filepath.Join(folder, "asked")
	for _, made := range []string{home, programs} {
		if err := os.Mkdir(made, 0o700); err != nil {
			t.Fatal(err)
		}
	}
	for name, answer := range map[string]string{"systemctl": "", "loginctl": loginctl} {
		text := "#!/bin/sh\necho \"" + name + " $*\" >> '" + log + "'\n" + answer + "\n"
		if err := os.WriteFile(filepath.Join(programs, name), []byte(text), 0o700); err != nil { //nolint:gosec // G306: it has to run.
			t.Fatal(err)
		}
	}
	t.Setenv("HOME", home)
	t.Setenv("PATH", programs+":"+os.Getenv("PATH"))
	before := systemdFolder
	systemdFolder = folder
	t.Cleanup(func() { systemdFolder = before })
	return home, func() []string {
		text, err := os.ReadFile(log) //nolint:gosec // G304: the test's own file.
		if err != nil {
			return nil
		}
		return strings.Split(strings.TrimSpace(string(text)), "\n")
	}
}

func TestInstallingKeepsTheRunnerGoingWithNobodyLoggedIn(t *testing.T) {
	// Arrange
	home, asked := madeUpSystemd(t, "")

	// Act
	err := Install(t.Context(), &script{})

	// Assert
	if err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(filepath.Join(home, ".config/systemd/user", unitName)); err != nil {
		t.Errorf("there's no unit: %v", err)
	}
	all := asked()
	lingered := slices.IndexFunc(all, func(line string) bool { return strings.Contains(line, "enable-linger") })
	if lingered < 0 || all[len(all)-1] != "systemctl --user restart "+unitName {
		t.Errorf("asked %q", all)
	}
}

func TestNothingIsInstalledWhenOnlyAnAdministratorCanAllowIt(t *testing.T) {
	// Arrange
	home, asked := madeUpSystemd(t, "case \"$*\" in *enable-linger*) echo 'Access denied' >&2; exit 1;; esac")

	// Act
	err := Install(t.Context(), &script{})

	// Assert
	if err == nil || !strings.Contains(err.Error(), "sudo loginctl enable-linger ") {
		t.Errorf("got %v", err)
	}
	if left, _ := os.ReadDir(home); len(left) > 0 {
		t.Errorf("it left %v behind", left)
	}
	if slices.ContainsFunc(asked(), func(line string) bool { return strings.HasPrefix(line, "systemctl") }) {
		t.Errorf("asked %q", asked())
	}
}

func TestAnAdministratorWhoHasAllowedItIsNotNeededAgain(t *testing.T) {
	// Arrange
	_, asked := madeUpSystemd(t, "case \"$1\" in show-user) echo yes;; *) exit 1;; esac")

	// Act
	err := Install(t.Context(), &script{})

	// Assert
	if err != nil {
		t.Errorf("got %v, after asking %q", err, asked())
	}
}

func TestAnotherAccountsHomeIsRefused(t *testing.T) {
	// Arrange
	if os.Getuid() == 0 {
		t.Skip("root owns the folder this uses")
	}
	madeUpSystemd(t, "")
	t.Setenv("HOME", "/")

	// Act
	err := Install(t.Context(), &script{})

	// Assert
	if err == nil || !strings.Contains(err.Error(), "another account's") {
		t.Errorf("got %v", err)
	}
}

func TestSystemctlIsToldOfTheAccountsOwnManager(t *testing.T) {
	// Arrange
	left := []string{"HOME=/home/sam", "XDG_RUNTIME_DIR=/run/user/0", "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/0/bus"}

	// Act
	environment := managerEnvironment(left, 1000)

	// Assert
	if want := []string{"HOME=/home/sam", "XDG_RUNTIME_DIR=/run/user/1000"}; !slices.Equal(environment, want) {
		t.Errorf("got %q", environment)
	}
}
