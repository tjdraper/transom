package documents

import (
	"os"

	"golang.org/x/sys/unix"
)

func cloneFile(file *os.File, path string) error {
	made, err := os.OpenFile(path, os.O_RDWR|os.O_CREATE|os.O_EXCL, 0o600) //nolint:gosec // G304: the runner's own data folder.
	if err != nil {
		return err //nolint:wrapcheck // Whatever it is, the text is copied instead.
	}
	err = unix.IoctlFileClone(int(made.Fd()), int(file.Fd()))
	if err == nil {
		err = made.Sync()
	}
	if closed := made.Close(); err == nil {
		err = closed
	}
	if err != nil {
		_ = os.Remove(path)
	}
	return err //nolint:wrapcheck // The same.
}
