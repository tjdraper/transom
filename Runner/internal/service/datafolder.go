package service

import (
	"fmt"
	"os"
	"path/filepath"
)

// DataFolder is where the runner keeps everything of its own.
//
// It ignores XDG_STATE_HOME, since the runner is started by systemd and its clients by a shell or a
// desktop. One set in only some of them would leave a client looking for the socket in another place.
func DataFolder() (string, error) {
	home, err := os.UserHomeDir()
	if err != nil {
		return "", fmt.Errorf("finding the home folder: %w", err)
	}
	return filepath.Join(home, dataFolder), nil
}

// CommandFolder is where the transom command keeps the runners this computer is paired with. The
// runner's own folder is only the runner's.
func CommandFolder() (string, error) {
	home, err := os.UserHomeDir()
	if err != nil {
		return "", fmt.Errorf("finding the home folder: %w", err)
	}
	return filepath.Join(home, commandFolder), nil
}

// Program is the path to this copy of transom, without links.
func Program() (string, error) {
	program, err := os.Executable()
	if err != nil {
		return "", fmt.Errorf("finding this program: %w", err)
	}
	if program, err = filepath.EvalSymlinks(program); err != nil {
		return "", fmt.Errorf("finding this program: %w", err)
	}
	return program, nil
}

// SocketPath is the runner's Unix socket in its data folder.
func SocketPath(dataFolder string) string {
	return filepath.Join(dataFolder, "runner.sock")
}
