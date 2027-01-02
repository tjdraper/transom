package service

import (
	"context"
	"errors"
	"fmt"
	"io/fs"
	"log/slog"
	"os"
	"path/filepath"
	"slices"
	"strings"

	"github.com/tjdraper/transom/Runner/internal/presence"
)

const unitName = "transom-runner.service"

// Install makes the running binary a systemd user service that starts at boot with nobody logged in,
// and starts it. Over an older one, it restarts it into this binary. Everything that can refuse, or
// needs a person, comes before the service is changed.
func Install(ctx context.Context, terminal presence.Terminal) error {
	program, err := Program()
	if err != nil {
		return err
	}
	unit, err := unitFor(program)
	if err != nil {
		return err
	}
	manager, err := findUserManager()
	if err != nil {
		return err
	}
	if manager.account.Uid == "0" {
		terminal.Say("Warning: you're installing this as root, so any device you pair can change everything on this computer. " +
			"Installed for an ordinary account, it could change only what that account can.\n")
	}
	if err := manager.keepRunning(ctx); err != nil {
		return err
	}
	if err := setUpPairing(ctx, terminal); err != nil {
		return err
	}
	path, err := unitPath()
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil { //nolint:gosec // G301: other programs keep their units there too.
		return fmt.Errorf("making systemd's folder: %w", err)
	}
	if err := os.WriteFile(path, unit, 0o644); err != nil { //nolint:gosec // G306: it holds no secret.
		return fmt.Errorf("writing the service: %w", err)
	}
	// Restarting starts it too, and `enable --now` would leave an older one running.
	for _, arguments := range [][]string{{"daemon-reload"}, {"enable", unitName}, {"restart", unitName}} {
		if err := manager.systemctl(ctx, arguments...); err != nil {
			return err
		}
	}
	return nil
}

// Restart has the installed service start again, if program is what it runs. It waits until the runner
// can be reached, and fails if it can't start.
func Restart(ctx context.Context, program string) (bool, error) {
	path, err := unitPath()
	if err != nil {
		return false, err
	}
	unit, err := os.ReadFile(path) //nolint:gosec // G304: the service's own file.
	if errors.Is(err, fs.ErrNotExist) {
		return false, nil
	}
	if err != nil {
		return false, fmt.Errorf("reading the service: %w", err)
	}
	if !slices.Contains(strings.Split(string(unit), "\n"), startLine(program)) {
		return false, nil
	}
	manager, err := findUserManager()
	if err != nil {
		return false, err
	}
	return true, manager.systemctl(ctx, "restart", unitName)
}

// startLine is how the service's file says what to run.
func startLine(program string) string {
	return "ExecStart=" + program + " runner"
}

func setUpPairing(ctx context.Context, terminal presence.Terminal) error {
	folder, err := DataFolder()
	if err != nil {
		return err
	}
	if err := os.MkdirAll(folder, 0o700); err != nil {
		return fmt.Errorf("making the data folder: %w", err)
	}
	return presence.New(folder, slog.New(slog.DiscardHandler)).SetUp(ctx, terminal) //nolint:wrapcheck // It says what failed.
}

// Uninstall stops the service and removes it. Lingering stays on, since other services may need it.
func Uninstall(ctx context.Context) error {
	path, err := unitPath()
	if err != nil {
		return err
	}
	if _, err := os.Stat(path); errors.Is(err, fs.ErrNotExist) {
		return errors.New("the runner isn't installed")
	}
	manager, err := findUserManager()
	if err != nil {
		return err
	}
	if err := manager.systemctl(ctx, "disable", "--now", unitName); err != nil {
		return err
	}
	if err := os.Remove(path); err != nil {
		return fmt.Errorf("removing the service: %w", err)
	}
	return manager.systemctl(ctx, "daemon-reload")
}

func unitPath() (string, error) {
	home, err := os.UserHomeDir()
	if err != nil {
		return "", fmt.Errorf("finding the home folder: %w", err)
	}
	return filepath.Join(home, ".config", "systemd", "user", unitName), nil
}

// unitFor sets no UMask, since the runner makes files in projects, which need the user's own.
func unitFor(program string) ([]byte, error) {
	if strings.ContainsAny(program, " \t\n\"'\\%$;") {
		return nil, errors.New("the path to this program has a character systemd reads specially. Move it somewhere plainer")
	}
	return []byte(`[Unit]
Description=Transom runner
# Without this, systemd gives up on a runner that fails a few times, and nobody can reach it.
StartLimitIntervalSec=0

[Service]
Type=notify
` + startLine(program) + `
Restart=always
RestartSec=5

[Install]
WantedBy=default.target
`), nil
}
