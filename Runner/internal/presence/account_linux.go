package presence

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"log/slog"
	"os"
	"os/exec"
	"os/user"
	"strings"
	"time"
)

// Full paths, since the user's PATH could lead to another program that takes any password. Arch has
// unix_chkpwd in /usr/bin, and Debian and Fedora in /usr/sbin.
var (
	checkers = []string{"/usr/sbin/unix_chkpwd", "/usr/bin/unix_chkpwd", "/sbin/unix_chkpwd"}
	tellers  = []string{"/usr/bin/passwd", "/bin/passwd"}
)

// wrongPassword is PAM_AUTH_ERR, which unix_chkpwd exits with.
const wrongPassword = 7

// New takes passwords on Linux, where a service has no screen to ask on.
func New(dataFolder string, log *slog.Logger) *Passwords {
	return NewPasswords(dataFolder, linuxAccount{checkers: checkers, tellers: tellers}, log)
}

type linuxAccount struct {
	checkers, tellers []string
}

// Password reads the second field of `passwd -S`: P for a password, and L or NP for a locked one or
// none. A password that nothing here can check is as good as none.
func (a linuxAccount) Password(ctx context.Context) Known {
	if installed(a.checkers) == "" {
		return HasNone
	}
	teller := installed(a.tellers)
	if teller == "" {
		return Unknown
	}
	ctx, stop := context.WithTimeout(ctx, 5*time.Second)
	defer stop()
	command := exec.CommandContext(ctx, teller, "-S") //nolint:gosec // G204: one of the paths above.
	command.Env = []string{"LC_ALL=C"}
	said, err := command.Output()
	if err != nil {
		return Unknown
	}
	fields := bytes.Fields(said)
	if len(fields) < 2 {
		return Unknown
	}
	switch string(fields[1]) {
	case "P", "PS":
		return HasPassword
	case "L", "LK", "NP":
		return HasNone
	default:
		return Unknown
	}
}

// Check has PAM's unix_chkpwd do it, which can read the password's hash, checks only its own user's,
// and needs no cgo. It takes the password on standard input, ending with a zero byte.
func (a linuxAccount) Check(ctx context.Context, password string) (bool, error) {
	if password == "" || len(password) > longestPassword || strings.ContainsRune(password, 0) {
		return false, nil
	}
	checker := installed(a.checkers)
	if checker == "" {
		return false, errors.New("PAM's unix_chkpwd isn't installed")
	}
	account, err := user.Current()
	if err != nil {
		return false, errors.New("the runner's account can't be found")
	}
	command := exec.CommandContext(ctx, checker, account.Username, "nonull") //nolint:gosec // G204: one of the paths above.
	command.Stdin = strings.NewReader(password + "\x00")
	command.Env = []string{}
	err = command.Run()
	var exit *exec.ExitError
	switch {
	case err == nil:
		return true, nil
	case errors.As(err, &exit) && exit.ExitCode() == wrongPassword:
		return false, nil
	case errors.As(err, &exit):
		return false, fmt.Errorf("unix_chkpwd failed, with status %d", exit.ExitCode())
	default:
		return false, errors.New("unix_chkpwd couldn't be run")
	}
}

func installed(paths []string) string {
	for _, path := range paths {
		if info, err := os.Stat(path); err == nil && info.Mode().IsRegular() {
			return path
		}
	}
	return ""
}
