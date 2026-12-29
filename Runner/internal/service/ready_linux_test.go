package service

import (
	"log/slog"
	"net"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestSystemdHearsOnceTheRunnerCanBeReached(t *testing.T) {
	// Arrange
	folder := shortFolder(t)
	address := filepath.Join(folder, "notify")
	systemd, err := (&net.ListenConfig{}).ListenPacket(t.Context(), "unixgram", address)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = systemd.Close() }()
	t.Setenv("NOTIFY_SOCKET", address)

	// Act
	go func() { _ = Run(t.Context(), optionsFor(folder, slog.New(slog.DiscardHandler))) }()
	_ = systemd.SetReadDeadline(time.Now().Add(10 * time.Second))
	message := make([]byte, 100)
	length, _, err := systemd.ReadFrom(message)

	// Assert
	if err != nil || string(message[:length]) != "READY=1" {
		t.Fatalf("got %q, %v", message[:length], err)
	}
	conn, err := (&net.Dialer{}).DialContext(t.Context(), "unix", SocketPath(folder))
	if err != nil {
		t.Fatalf("it can't be reached: %v", err)
	}
	_ = conn.Close()
	if left := os.Getenv("NOTIFY_SOCKET"); left != "" {
		t.Errorf("NOTIFY_SOCKET is still %q", left)
	}
}
