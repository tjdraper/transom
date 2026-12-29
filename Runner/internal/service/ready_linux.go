package service

import (
	"context"
	"fmt"
	"net"
	"os"
)

// tellReady tells systemd that clients can connect, for its `systemctl restart` to wait for
// (sd_notify(3)). Anything else that starts the runner leaves NOTIFY_SOCKET out.
func tellReady(ctx context.Context) error {
	address := os.Getenv("NOTIFY_SOCKET")
	if address == "" {
		return nil
	}
	// A program the runner starts mustn't speak for it.
	if err := os.Unsetenv("NOTIFY_SOCKET"); err != nil {
		return fmt.Errorf("clearing NOTIFY_SOCKET: %w", err)
	}
	conn, err := (&net.Dialer{}).DialContext(ctx, "unixgram", address)
	if err != nil {
		return fmt.Errorf("reaching systemd: %w", err)
	}
	defer func() { _ = conn.Close() }()
	if _, err := conn.Write([]byte("READY=1")); err != nil {
		return fmt.Errorf("telling systemd: %w", err)
	}
	return nil
}
