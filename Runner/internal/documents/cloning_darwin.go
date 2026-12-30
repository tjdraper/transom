package documents

import (
	"os"

	"golang.org/x/sys/unix"
)

func cloneFile(file *os.File, path string) error {
	if err := unix.Fclonefileat(int(file.Fd()), unix.AT_FDCWD, path, unix.CLONE_NOFOLLOW|unix.CLONE_NOOWNERCOPY); err != nil {
		return err //nolint:wrapcheck // Whatever it is, the text is copied instead.
	}
	if err := os.Chmod(path, 0o600); err != nil {
		_ = os.Remove(path)
		return err //nolint:wrapcheck // The same.
	}
	return nil
}
