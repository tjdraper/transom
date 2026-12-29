package listening

import (
	"context"
	"log/slog"
	"net"
	"net/netip"
	"slices"
	"sync"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// computer is a made-up one, whose addresses the test changes.
type computer struct {
	mu      sync.Mutex
	here    []netip.Addr
	changes chan struct{}
	served  chan net.Conn
}

func (c *computer) has(texts ...string) {
	c.mu.Lock()
	c.here = nil
	for _, text := range texts {
		c.here = append(c.here, netip.MustParseAddr(text))
	}
	c.mu.Unlock()
	select {
	case c.changes <- struct{}{}:
	default:
	}
}

func run(t *testing.T, folder string, hasKey bool) (*Listeners, *computer, func()) {
	t.Helper()
	return runWith(t, folder, hasKey, nil)
}

func runWith(t *testing.T, folder string, hasKey bool, change func(*Listeners)) (*Listeners, *computer, func()) {
	t.Helper()
	c := &computer{changes: make(chan struct{}, 1), served: make(chan net.Conn, 8)}
	listeners, err := Load(Options{
		DataFolder: folder, Log: slog.New(slog.DiscardHandler),
		Serve: func(conn net.Conn) { c.served <- conn },
		Here: func() ([]netip.Addr, error) {
			c.mu.Lock()
			defer c.mu.Unlock()
			return slices.Clone(c.here), nil
		},
		Watch: func(context.Context) (<-chan struct{}, error) { return c.changes, nil },
	})
	if err != nil {
		t.Fatal(err)
	}
	if change != nil {
		change(listeners)
	}
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	go func() { defer close(done); listeners.Run(ctx, hasKey) }()
	stop := sync.OnceFunc(func() { cancel(); <-done })
	t.Cleanup(stop)
	return listeners, c, stop
}

// freePort is one nothing uses, which another program could still take before the test does.
func freePort(t *testing.T) string {
	t.Helper()
	listener, err := (&net.ListenConfig{}).Listen(t.Context(), "tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = listener.Close() }()
	return listener.Addr().String()
}

func isOpen(t *testing.T, address string) bool {
	t.Helper()
	conn, err := (&net.Dialer{Timeout: time.Second}).DialContext(t.Context(), "tcp", address)
	if err != nil {
		return false
	}
	_ = conn.Close()
	return true
}

func eventually(t *testing.T, isTrue func() bool) bool {
	t.Helper()
	for range 200 {
		if isTrue() {
			return true
		}
		time.Sleep(10 * time.Millisecond)
	}
	return false
}

func TestNothingIsOpenUntilItIsChosenAndTheChoiceIsKept(t *testing.T) {
	// Arrange
	folder, address := t.TempDir(), freePort(t)
	listeners, _, stop := run(t, folder, true)
	before := listeners.Status()

	// Act
	refusal := listeners.Choose(t.Context(), []string{address, address})
	chosen, wasOpen := listeners.Status(), isOpen(t, address)
	stop()
	afterwards := isOpen(t, address)
	again, _, _ := run(t, folder, true)
	isKept := eventually(t, func() bool { return isOpen(t, address) })
	cleared := again.Choose(t.Context(), nil)

	// Assert
	if len(before) != 0 {
		t.Errorf("at first, got %v", before)
	}
	want := []protocol.Listener{{Address: address, State: "listening"}}
	if refusal != nil || !slices.Equal(chosen, want) || !wasOpen {
		t.Errorf("once chosen, got %v, %v, open: %v", refusal, chosen, wasOpen)
	}
	if afterwards || !isKept {
		t.Errorf("open once stopped: %v, and after a restart: %v", afterwards, isKept)
	}
	if cleared != nil || len(again.Status()) != 0 || isOpen(t, address) {
		t.Errorf("once cleared, got %v, %v", cleared, again.Status())
	}
}

func TestAnAddressIsOpenOnlyWhileTheComputerHasIt(t *testing.T) {
	// Arrange
	stand := make(chan net.Listener, 1)
	listeners, computer, _ := runWith(t, t.TempDir(), true, func(l *Listeners) {
		// The test's computer doesn't have the address, so another stands in for it.
		l.listen = func(ctx context.Context, _, _ string) (net.Listener, error) {
			listener, err := (&net.ListenConfig{}).Listen(ctx, "tcp4", "127.0.0.1:0")
			stand <- listener
			return listener, err //nolint:wrapcheck // The test's own.
		}
	})
	if refusal := listeners.Choose(t.Context(), []string{"192.0.2.1:4600"}); refusal != nil {
		t.Fatal(refusal)
	}
	without := listeners.Status()

	// Act
	computer.has("192.0.2.1")
	isListening := eventually(t, func() bool { return listeners.Status()[0].State == "listening" })
	reachable := listeners.Reachable()
	computer.has()
	isGone := eventually(t, func() bool { return listeners.Status()[0].Reason == errNotHere.Error() })

	// Assert
	if without[0].State != "failed" || without[0].Reason != errNotHere.Error() {
		t.Errorf("without it, got %v", without)
	}
	if !isListening || !slices.Equal(reachable, []string{"192.0.2.1:4600"}) {
		t.Errorf("once the computer has it, listening: %v, reachable at %v", isListening, reachable)
	}
	if !isGone || isOpen(t, (<-stand).Addr().String()) {
		t.Errorf("once it's gone, the status says so: %v", isGone)
	}
}

func TestAPortInUseSaysSo(t *testing.T) {
	// Arrange
	taken, err := (&net.ListenConfig{}).Listen(t.Context(), "tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = taken.Close() }()
	listeners, _, _ := run(t, t.TempDir(), true)

	// Act
	refusal := listeners.Choose(t.Context(), []string{taken.Addr().String()})

	// Assert
	if status := listeners.Status(); refusal != nil || status[0].Reason != errInUse.Error() {
		t.Errorf("got %v, %v", refusal, status)
	}
}

func TestNothingOpensWithoutTheRunnersKey(t *testing.T) {
	// Arrange
	address := freePort(t)
	listeners, _, _ := run(t, t.TempDir(), false)

	// Act
	refusal := listeners.Choose(t.Context(), []string{address})

	// Assert
	if refusal != nil || listeners.Status()[0].Reason != errNoKey.Error() || isOpen(t, address) {
		t.Errorf("got %v, %v", refusal, listeners.Status())
	}
}

func TestOnlyWholeAddressesAreTaken(t *testing.T) {
	for _, text := range []string{
		"", "desk.example:4600", "192.0.2.1", "192.0.2.1:0", "192.0.2.1:70000", ":4600", "[fe80::1%en0]:4600", "224.0.0.1:4600",
	} {
		if _, refusal := Parse([]string{text}); refusal == nil {
			t.Errorf("%q was accepted", text)
		}
	}
	parsed, refusal := Parse([]string{"[::ffff:192.0.2.1]:4600", "192.0.2.1:4600", "[2001:db8::1]:4600", "0.0.0.0:4600"})
	if refusal != nil || len(parsed) != 3 {
		t.Errorf("got %v, %v", parsed, refusal)
	}
}

func TestListeningEverywhereOffersWhatAnotherComputerCanReach(t *testing.T) {
	// Arrange
	listeners, computer, _ := run(t, t.TempDir(), true)
	computer.has("127.0.0.1", "10.0.0.9", "fe80::1", "2001:db8::1", "169.254.0.1", "100.64.0.2")
	listeners.mu.Lock()
	listeners.states = []state{{address: netip.MustParseAddrPort("0.0.0.0:4600")}}
	listeners.mu.Unlock()

	// Act
	reachable := listeners.Reachable()

	// Assert
	if !slices.Equal(reachable, []string{"10.0.0.9:4600", "100.64.0.2:4600"}) {
		t.Errorf("got %v", reachable)
	}
}
