package service

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io/fs"
	"log/slog"
	"os"
	"os/exec"
	"os/user"
	"path/filepath"
	"strings"

	"github.com/tjdraper/transom/Runner/internal/presence"
)

const unitName = "transom-runner.service"

// Install makes the running binary a systemd user service, starts it, and turns on lingering, so it
// starts at boot with nobody logged in. Over an older one, it restarts it into this binary. It first
// asks for a pairing password when the account needs one, so stopping there leaves nothing behind.
func Install(ctx context.Context, terminal presence.Terminal) error {
	if err := setUpPairing(ctx, terminal); err != nil {
		return err
	}
	program, err := os.Executable()
	if err != nil {
		return fmt.Errorf("finding this program: %w", err)
	}
	if program, err = filepath.EvalSymlinks(program); err != nil {
		return fmt.Errorf("finding this program: %w", err)
	}
	unit, err := unitFor(program)
	if err != nil {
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
		if err := systemctl(ctx, arguments...); err != nil {
			return err
		}
	}
	return linger(ctx)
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
	if err := systemctl(ctx, "disable", "--now", unitName); err != nil {
		return err
	}
	if err := os.Remove(path); err != nil {
		return fmt.Errorf("removing the service: %w", err)
	}
	return systemctl(ctx, "daemon-reload")
}

func linger(ctx context.Context) error {
	account, err := user.Current()
	if err != nil {
		return fmt.Errorf("finding your account: %w", err)
	}
	said, err := exec.CommandContext(ctx, "loginctl", "enable-linger", account.Username).CombinedOutput() //nolint:gosec // G204: the user's own name.
	if err != nil {
		return fmt.Errorf("the runner is running, but it won't start until you log in. To start it at boot, run "+
			"`sudo loginctl enable-linger %s`: %w: %s", account.Username, err, bytes.TrimSpace(said))
	}
	return nil
}

func systemctl(ctx context.Context, arguments ...string) error {
	said, err := exec.CommandContext(ctx, "systemctl", append([]string{"--user"}, arguments...)...).CombinedOutput() //nolint:gosec // G204: the arguments are all above.
	if err != nil {
		return fmt.Errorf("systemctl --user %s: %w: %s", strings.Join(arguments, " "), err, bytes.TrimSpace(said))
	}
	return nil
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
ExecStart=` + program + ` runner
Restart=always
RestartSec=5

[Install]
WantedBy=default.target
`), nil
}
