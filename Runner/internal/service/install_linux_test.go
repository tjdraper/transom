package service

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestTheUnitStartsThisProgramAndKeepsItRunning(t *testing.T) {
	// Act
	unit, err := unitFor("/home/sam/.local/lib/transom/transom")

	// Assert
	if err != nil {
		t.Fatal(err)
	}
	for _, line := range []string{
		"ExecStart=/home/sam/.local/lib/transom/transom runner\n", "Type=notify\n", "Restart=always\n", "StartLimitIntervalSec=0\n",
		"WantedBy=default.target\n",
	} {
		if !strings.Contains(string(unit), "\n"+line) {
			t.Errorf("the unit lacks %q:\n%s", line, unit)
		}
	}
}

func TestRestartLeavesAServiceThatRunsAnotherCopyAlone(t *testing.T) {
	// Arrange
	home := t.TempDir()
	t.Setenv("HOME", home)
	folder := filepath.Join(home, ".config", "systemd", "user")
	unit, err := unitFor("/opt/transom/transom")
	if err != nil {
		t.Fatal(err)
	}
	if err := errors.Join(os.MkdirAll(folder, 0o700), os.WriteFile(filepath.Join(folder, unitName), unit, 0o600)); err != nil {
		t.Fatal(err)
	}

	// Act
	restarted, err := Restart(t.Context(), "/home/sam/.local/lib/transom/transom")

	// Assert
	if restarted || err != nil {
		t.Errorf("got %v, %v", restarted, err)
	}
}

func TestTheUnitRefusesAPathSystemdWouldReadSpecially(t *testing.T) {
	for _, program := range []string{"/home/sam/my apps/transom", "/home/sam/%h/transom", "/tmp/a\nExecStartPre=/bin/sh"} {
		if _, err := unitFor(program); err == nil {
			t.Errorf("%q was accepted", program)
		}
	}
}
