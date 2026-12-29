package limiting

import (
	"strconv"
	"testing"
	"time"
)

func TestFailuresLimitOnlyTheirOwnKeyUntilTheOldestIsOldEnough(t *testing.T) {
	// Arrange
	now := time.Date(2026, 12, 11, 15, 0, 0, 0, time.UTC)
	limiter := New()
	limiter.Now = func() time.Time { return now }
	for range failuresAtMost {
		if wait := limiter.Wait("a"); wait != 0 {
			t.Fatalf("limited early, for %v", wait)
		}
		limiter.Failed("a")
		now = now.Add(time.Minute)
	}

	// Act
	limited, other := limiter.Wait("a"), limiter.Wait("b")
	limiter.Failed("a")
	now = now.Add(limited)
	after := limiter.Wait("a")

	// Assert
	if limited != 10*time.Minute || other != 0 || after != 0 {
		t.Errorf("got %v, %v for another key, and %v afterwards", limited, other, after)
	}
}

func TestAFloodOfKeysIsBounded(t *testing.T) {
	// Arrange
	limiter := New()

	// Act
	for i := range keysAtMost + 10 {
		limiter.Failed(strconv.Itoa(i))
	}

	// Assert
	if len(limiter.failures) != keysAtMost {
		t.Errorf("%d keys are kept", len(limiter.failures))
	}
}
