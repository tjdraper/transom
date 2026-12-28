package addresses

import (
	"context"
	"testing"
	"time"
)

func TestWatchStopsWhenItsContextIsCancelled(t *testing.T) {
	// Arrange
	ctx, cancel := context.WithCancel(t.Context())
	changes, err := Watch(ctx)
	if err != nil {
		t.Fatal(err)
	}

	// Act
	cancel()

	// Assert
	deadline := time.After(5 * time.Second)
	for {
		select {
		case _, open := <-changes:
			if !open {
				return
			}
		case <-deadline:
			t.Fatal("watching went on after it was cancelled")
		}
	}
}

func TestSignalNeverWaitsForAReader(t *testing.T) {
	// Arrange
	changes := make(chan struct{}, 1)

	// Act
	signal(changes)
	signal(changes)

	// Assert
	if len(changes) != 1 {
		t.Errorf("%d wakes are waiting, want 1", len(changes))
	}
}
