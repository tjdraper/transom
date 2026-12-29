package service

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"os/user"
	"slices"
	"strconv"
	"strings"
	"syscall"
	"time"
)

// systemdFolder is there only while systemd runs the computer (sd_booted(3)).
var systemdFolder = "/run/systemd/system"

// managerStartsWithin is how long systemd can take to start running an account's services.
const managerStartsWithin = 15 * time.Second

// userManager is the systemd that runs the account's own services.
type userManager struct {
	account *user.User
}

func findUserManager() (userManager, error) {
	if _, err := os.Stat(systemdFolder); err != nil {
		return userManager{}, errors.New("this needs systemd, which isn't running this computer. " +
			"Have whatever does run `transom runner` instead")
	}
	account, err := user.Current()
	if err != nil {
		return userManager{}, fmt.Errorf("finding your account: %w", err)
	}
	return userManager{account: account}, refuseBorrowedHome()
}

// refuseBorrowedHome is for sudo and su, which can leave the home folder of whoever ran them. The
// runner's files would go there, belonging to another account, and the service wouldn't look there.
func refuseBorrowedHome() error {
	home, err := os.UserHomeDir()
	if err != nil {
		return fmt.Errorf("finding the home folder: %w", err)
	}
	info, err := os.Stat(home)
	if err != nil {
		return fmt.Errorf("looking at the home folder: %w", err)
	}
	if stat, ok := info.Sys().(*syscall.Stat_t); ok && int(stat.Uid) != os.Getuid() {
		return errors.New("the home folder here is another account's. Run this without sudo to install it for your own account, " +
			"or from `sudo -i` to install it for root")
	}
	return nil
}

// keepRunning has systemd run the account's services from boot, with nobody logged in. An account
// that isn't logged in the ordinary way, such as through su, has none running until then.
func (m userManager) keepRunning(ctx context.Context) error {
	if !m.isKeptRunning(ctx) {
		//nolint:gosec // G204: the user's own name.
		said, err := exec.CommandContext(ctx, "loginctl", "--no-ask-password", "enable-linger", m.account.Username).CombinedOutput()
		if err != nil {
			return fmt.Errorf("nothing was installed, since only an administrator can let the runner go on here with nobody logged in. "+
				"Have one run `sudo loginctl enable-linger %s`, and then install it again: %w: %s", m.account.Username, err, bytes.TrimSpace(said))
		}
	}
	return m.await(ctx)
}

func (m userManager) isKeptRunning(ctx context.Context) bool {
	//nolint:gosec // G204: the same.
	said, err := exec.CommandContext(ctx, "loginctl", "show-user", m.account.Username, "--property=Linger", "--value").Output()
	return err == nil && string(bytes.TrimSpace(said)) == "yes"
}

// await asks again and again, since nothing says when a manager that's starting can be reached.
func (m userManager) await(ctx context.Context) error {
	deadline := time.After(managerStartsWithin)
	for {
		err := m.systemctl(ctx, "show-environment")
		if err == nil {
			return nil
		}
		select {
		case <-time.After(200 * time.Millisecond):
		case <-deadline:
			return fmt.Errorf("nothing was installed, since systemd isn't running services for your account: %w", err)
		case <-ctx.Done():
			return ctx.Err() //nolint:wrapcheck // The caller knows what was cancelled.
		}
	}
}

func (m userManager) systemctl(ctx context.Context, arguments ...string) error {
	command := exec.CommandContext(ctx, "systemctl", append([]string{"--user"}, arguments...)...) //nolint:gosec // G204: the arguments are all in this package.
	command.Env = managerEnvironment(os.Environ(), os.Getuid())
	said, err := command.CombinedOutput()
	if err != nil {
		return fmt.Errorf("systemctl --user %s: %w: %s", strings.Join(arguments, " "), err, bytes.TrimSpace(said))
	}
	return nil
}

// managerEnvironment says where the account's manager is. A login over SSH does already, but su and
// sudo leave it out, or leave the one of whoever ran them.
func managerEnvironment(environment []string, uid int) []string {
	kept := slices.DeleteFunc(slices.Clone(environment), func(variable string) bool {
		return strings.HasPrefix(variable, "XDG_RUNTIME_DIR=") || strings.HasPrefix(variable, "DBUS_SESSION_BUS_ADDRESS=")
	})
	return append(kept, "XDG_RUNTIME_DIR=/run/user/"+strconv.Itoa(uid))
}
