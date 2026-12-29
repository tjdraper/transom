// Package listening opens the network addresses a person has chosen, and none by default.
package listening

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net"
	"net/netip"
	"path/filepath"
	"slices"
	"sync"
	"syscall"
	"time"

	"github.com/tjdraper/transom/Runner/internal/addresses"
	"github.com/tjdraper/transom/Runner/internal/privatefiles"
	"github.com/tjdraper/transom/Runner/internal/protocol"
)

const (
	// settling gathers changes to the computer's addresses that come together, such as when a VPN
	// connects.
	settling = 250 * time.Millisecond

	// firstRetry and lastRetry are how long to wait to try an address again, which doubles in between.
	firstRetry = 5 * time.Second
	lastRetry  = 5 * time.Minute

	addressesAtMost = 32
)

// vanished has the system notice a device that went away, without waking the runner.
var vanished = net.KeepAliveConfig{Enable: true, Idle: time.Minute, Interval: 15 * time.Second, Count: 4}

var (
	errNotHere = errors.New("This computer doesn't have that address.") //nolint:revive,staticcheck // ST1005: people read it as a sentence.
	errNoKey   = errors.New("The runner couldn't read its key.")        //nolint:revive,staticcheck // ST1005: the same.
)

// Options are what listeners need.
type Options struct {
	DataFolder string
	Log        *slog.Logger
	// Serve takes each connection, and returns at once.
	Serve func(net.Conn)
	// Here and Watch are the computer's own addresses, and when they change.
	Here  func() ([]netip.Addr, error)
	Watch func(context.Context) (<-chan struct{}, error)
}

type savedFile struct {
	Addresses []netip.AddrPort `json:"addresses"`
}

// Listeners are the addresses the runner listens on.
type Listeners struct {
	Options

	file  string
	asked chan request
	// listen is the system's own, except in tests.
	listen func(ctx context.Context, network, address string) (net.Listener, error)

	// Only Run uses these.
	chosen []netip.AddrPort
	open   map[netip.AddrPort]net.Listener
	hasKey bool

	mu     sync.Mutex
	states []state
}

type state struct {
	address netip.AddrPort
	failure error
}

type request struct {
	addresses []netip.AddrPort
	done      chan error
}

// Load reads the chosen addresses, and opens none until Run. A list that can't be understood is set
// aside, which leaves none.
func Load(options Options) (*Listeners, error) {
	if options.Here == nil {
		options.Here = Here
	}
	if options.Watch == nil {
		options.Watch = addresses.Watch
	}
	l := &Listeners{
		Options: options, file: filepath.Join(options.DataFolder, "listeners.json"),
		asked: make(chan request), open: map[netip.AddrPort]net.Listener{},
		listen: (&net.ListenConfig{KeepAliveConfig: vanished}).Listen,
	}
	saved, wasDamaged, err := privatefiles.ReadJSON[savedFile](l.file)
	if err != nil {
		return nil, fmt.Errorf("reading the chosen addresses: %w", err)
	}
	if wasDamaged {
		l.Log.Error("the list of chosen addresses was damaged, so it was set aside")
	}
	l.chosen = saved.Addresses
	return l, nil
}

// Parse reads addresses as `runner/setListeners` takes them. A name isn't one, since what it leads to
// is up to whoever answers for it.
func Parse(texts []string) ([]netip.AddrPort, *protocol.Error) {
	if len(texts) > addressesAtMost {
		return nil, protocol.InvalidParams()
	}
	var parsed []netip.AddrPort
	for _, text := range texts {
		address, err := netip.ParseAddrPort(text)
		if err != nil || address.Port() == 0 || address.Addr().Zone() != "" || address.Addr().IsMulticast() {
			return nil, protocol.InvalidParams()
		}
		address = netip.AddrPortFrom(address.Addr().Unmap(), address.Port())
		if !slices.Contains(parsed, address) {
			parsed = append(parsed, address)
		}
	}
	return parsed, nil
}

// Choose replaces the addresses, and returns once each is open or has failed.
func (l *Listeners) Choose(ctx context.Context, texts []string) *protocol.Error {
	parsed, refusal := Parse(texts)
	if refusal != nil {
		return refusal
	}
	asked := request{addresses: parsed, done: make(chan error, 1)}
	select {
	case l.asked <- asked:
	case <-ctx.Done():
		return protocol.Cancelled()
	}
	if err := <-asked.done; err != nil {
		l.Log.Error("the chosen addresses couldn't be written", "error", err)
		return protocol.Failed()
	}
	return nil
}

// Status is each chosen address, and whether it's open.
func (l *Listeners) Status() []protocol.Listener {
	l.mu.Lock()
	defer l.mu.Unlock()
	listeners := []protocol.Listener{}
	for _, state := range l.states {
		listener := protocol.Listener{Address: state.address.String(), State: "listening"}
		if state.failure != nil {
			listener.State, listener.Reason = "failed", state.failure.Error()
		}
		listeners = append(listeners, listener)
	}
	return listeners
}

// Reachable is where a new device can find the runner. For one that listens on every address, it's
// each that another computer could reach.
func (l *Listeners) Reachable() []string {
	l.mu.Lock()
	states := slices.Clone(l.states)
	l.mu.Unlock()
	var reachable []string
	for _, state := range states {
		if state.failure != nil {
			continue
		}
		if !state.address.Addr().IsUnspecified() {
			reachable = append(reachable, state.address.String())
			continue
		}
		here, err := l.Here()
		if err != nil {
			l.Log.Warn("couldn't read this computer's addresses")
		}
		for _, address := range here {
			if address.Is4() == state.address.Addr().Is4() && !address.IsLoopback() && !address.IsLinkLocalUnicast() {
				reachable = append(reachable, netip.AddrPortFrom(address, state.address.Port()).String())
			}
		}
	}
	slices.Sort(reachable)
	return slices.Compact(reachable)
}

// Here is every address this computer has.
func Here() ([]netip.Addr, error) {
	found, err := net.InterfaceAddrs()
	if err != nil {
		return nil, fmt.Errorf("reading this computer's addresses: %w", err)
	}
	var here []netip.Addr
	for _, address := range found {
		if prefix, err := netip.ParsePrefix(address.String()); err == nil {
			here = append(here, prefix.Addr().Unmap())
		}
	}
	return here, nil
}

// Run keeps the chosen addresses open until ctx is cancelled. Without the runner's key, it opens none.
func (l *Listeners) Run(ctx context.Context, hasKey bool) {
	l.hasKey = hasKey
	watch := watch{listeners: l}
	defer watch.stop()
	defer l.closeAll()
	retry := firstRetry
	for {
		// Watching starts first, so a change while they're being opened isn't missed.
		watch.follow(ctx, hasKey && slices.ContainsFunc(l.chosen, comesAndGoes))
		var again <-chan time.Time
		if l.openChosen(ctx, watch.isBlind) {
			// Nothing announces that a port is free again, or that an address is ready to be used.
			again = time.After(retry)
		}
		select {
		case <-ctx.Done():
			return
		case asked := <-l.asked:
			err := privatefiles.WriteJSON(l.file, savedFile{Addresses: asked.addresses})
			if err == nil {
				l.chosen, retry = asked.addresses, firstRetry
				watch.follow(ctx, hasKey && slices.ContainsFunc(l.chosen, comesAndGoes))
				l.openChosen(ctx, watch.isBlind)
			}
			asked.done <- err
		case _, isWatching := <-watch.changes:
			if !isWatching {
				watch.ended(ctx)
				continue
			}
			retry = firstRetry
			select {
			case <-ctx.Done():
				return
			case <-time.After(settling):
			}
		case <-again:
			retry = min(2*retry, lastRetry)
		}
	}
}

// comesAndGoes is whether the computer can gain or lose the address.
func comesAndGoes(address netip.AddrPort) bool {
	return !address.Addr().IsUnspecified() && !address.Addr().IsLoopback()
}

// openChosen opens what's chosen and closes the rest, and reports whether to try again later.
func (l *Listeners) openChosen(ctx context.Context, isBlind bool) (triesAgain bool) {
	for address, listener := range l.open {
		if !slices.Contains(l.chosen, address) {
			_ = listener.Close()
			delete(l.open, address)
		}
	}
	var here []netip.Addr
	var unread error
	if slices.ContainsFunc(l.chosen, comesAndGoes) {
		if here, unread = l.Here(); unread != nil {
			l.Log.Warn("couldn't read this computer's addresses")
			triesAgain = true
		}
	}
	states := make([]state, 0, len(l.chosen))
	for _, address := range l.chosen {
		failure := errNoKey
		if l.hasKey {
			isHere := !comesAndGoes(address) || unread != nil || slices.Contains(here, address.Addr())
			failure = l.openOne(ctx, address, isHere)
			triesAgain = triesAgain || (failure != nil && (isHere || isBlind))
		}
		states = append(states, state{address: address, failure: failure})
	}
	l.mu.Lock()
	isNews := !slices.Equal(l.states, states)
	l.states = states
	l.mu.Unlock()
	if isNews {
		l.Log.Info("the runner's addresses changed", "listening", len(l.open), "failed", len(states)-len(l.open))
	}
	return triesAgain
}

func (l *Listeners) openOne(ctx context.Context, address netip.AddrPort, isHere bool) error {
	listener := l.open[address]
	switch {
	case !isHere:
		if listener != nil {
			_ = listener.Close()
			delete(l.open, address)
		}
		return errNotHere
	case listener != nil:
		return nil
	}
	// Without the number, Go would open 0.0.0.0 on every IPv6 address too.
	network := "tcp6"
	if address.Addr().Is4() {
		network = "tcp4"
	}
	listener, err := l.listen(ctx, network, address.String())
	if err != nil {
		return reason(err)
	}
	l.open[address] = listener
	go l.accept(ctx, listener)
	return nil
}

// The reasons are compared, so each is made once.
var (
	errInUse   = errors.New("Another program is using that port.")           //nolint:revive,staticcheck // ST1005: the same.
	errDenied  = errors.New("The runner isn't allowed to use that port.")    //nolint:revive,staticcheck // ST1005: the same.
	errRefused = errors.New("The system didn't let the runner listen here.") //nolint:revive,staticcheck // ST1005: the same.
)

func reason(err error) error {
	switch {
	case errors.Is(err, syscall.EADDRINUSE):
		return errInUse
	case errors.Is(err, syscall.EACCES):
		return errDenied
	case errors.Is(err, syscall.EADDRNOTAVAIL):
		return errNotHere
	default:
		return errRefused
	}
}

func (l *Listeners) accept(ctx context.Context, listener net.Listener) {
	for {
		conn, err := listener.Accept()
		switch {
		case err == nil:
			l.Serve(conn)
		case ctx.Err() != nil, errors.Is(err, net.ErrClosed):
			return
		default:
			// Such as when too many files are open, which nothing announces the end of.
			l.Log.Warn("couldn't accept a connection")
			select {
			case <-ctx.Done():
				return
			case <-time.After(time.Second):
			}
		}
	}
}

func (l *Listeners) closeAll() {
	for _, listener := range l.open {
		_ = listener.Close()
	}
}
