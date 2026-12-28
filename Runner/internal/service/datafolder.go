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

// SocketPath is the runner's Unix socket in its data folder.
func SocketPath(dataFolder string) string {
	return filepath.Join(dataFolder, "runner.sock")
}
