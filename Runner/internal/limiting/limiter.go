// Package limiting stops guessing.
package limiting

import (
	"crypto/sha256"
	"sync"
	"time"
)

const (
	// failuresAtMost within window is how many a key can have before it has to wait.
	failuresAtMost = 5
	window         = 15 * time.Minute

	// keysAtMost keeps a flood of made-up keys from using up memory.
	keysAtMost = 4096
)

// Limiter counts failures by key, such as an address.
type Limiter struct {
	Now func() time.Time

	mu sync.Mutex
	// failures are by the key's hash, since a stranger can choose a very long key.
	failures map[[sha256.Size]byte][]time.Time
}

// New makes one with no failures.
func New() *Limiter {
	return &Limiter{Now: time.Now, failures: map[[sha256.Size]byte][]time.Time{}}
}

// Wait is how long key has to wait, or zero.
func (l *Limiter) Wait(key string) time.Duration {
	l.mu.Lock()
	defer l.mu.Unlock()
	hash := sha256.Sum256([]byte(key))
	now := l.Now()
	failures := l.recent(hash, now)
	if len(failures) < failuresAtMost {
		return 0
	}
	return failures[0].Add(window).Sub(now)
}

// Failed counts a failure.
func (l *Limiter) Failed(key string) {
	l.mu.Lock()
	defer l.mu.Unlock()
	hash := sha256.Sum256([]byte(key))
	now := l.Now()
	failures := l.recent(hash, now)
	if len(failures) == failuresAtMost {
		return
	}
	if len(failures) == 0 && len(l.failures) >= keysAtMost {
		l.dropOldest()
	}
	l.failures[hash] = append(failures, now)
}

// recent needs the lock.
func (l *Limiter) recent(hash [sha256.Size]byte, now time.Time) []time.Time {
	failures := l.failures[hash]
	for len(failures) > 0 && now.Sub(failures[0]) >= window {
		failures = failures[1:]
	}
	if len(failures) == 0 {
		delete(l.failures, hash)
		return nil
	}
	l.failures[hash] = failures
	return failures
}

// dropOldest needs the lock.
func (l *Limiter) dropOldest() {
	var oldest [sha256.Size]byte
	var at time.Time
	for hash, failures := range l.failures {
		if last := failures[len(failures)-1]; at.IsZero() || last.Before(at) {
			oldest, at = hash, last
		}
	}
	delete(l.failures, oldest)
}
