package connections

import (
	"context"
	"crypto/rand"
	"crypto/tls"
	"encoding/base64"
	"net"
	"net/netip"
	"slices"
	"sync"
	"time"

	"github.com/tjdraper/transom/Runner/internal/signingin"
)

const (
	// signingInTakes is the longest a connection from the network can go without signing in, from when
	// it's accepted.
	signingInTakes = 30 * time.Second

	visitorsAtMost        = 64
	visitorsAtMostPerHost = 8

	// waitingForVisitorAtMost is how many bytes can wait for a connection that hasn't signed in.
	waitingForVisitorAtMost = 256 << 10
)

// visit is a connection from the network, which has to sign in.
type visit struct {
	address netip.Addr
	nonce   string
	conn    net.Conn
	timer   *time.Timer
	// device is empty until it has signed in. The server's lock guards it.
	device string
}

// visitors are the connections that haven't signed in yet, the oldest first.
type visitors struct {
	signingInTakes time.Duration

	mu      sync.Mutex
	waiting []*visit
}

// enter makes room by closing the oldest, so whoever holds many open can't keep a device out.
func (v *visitors) enter(conn net.Conn) *visit {
	address := addressOf(conn)
	nonce := make([]byte, 32)
	// It never fails, by its documentation.
	_, _ = rand.Read(nonce)
	arrived := &visit{address: address, nonce: base64.StdEncoding.EncodeToString(nonce), conn: conn}
	host := signingin.Block(address)
	isSameHost := func(other *visit) bool { return signingin.Block(other.address) == host }

	v.mu.Lock()
	defer v.mu.Unlock()
	fromHost := 0
	for _, other := range v.waiting {
		if isSameHost(other) {
			fromHost++
		}
	}
	switch {
	case fromHost >= visitorsAtMostPerHost:
		v.expel(slices.IndexFunc(v.waiting, isSameHost))
	case len(v.waiting) >= visitorsAtMost:
		v.expel(0)
	}
	arrived.timer = time.AfterFunc(v.signingInTakes, func() { _ = conn.Close() })
	v.waiting = append(v.waiting, arrived)
	return arrived
}

// expel needs the lock.
func (v *visitors) expel(index int) {
	oldest := v.waiting[index]
	v.waiting = slices.Delete(v.waiting, index, index+1)
	oldest.timer.Stop()
	_ = oldest.conn.Close()
}

// leave is for one that has signed in, or is closed.
func (v *visitors) leave(leaving *visit) {
	v.mu.Lock()
	defer v.mu.Unlock()
	leaving.timer.Stop()
	v.waiting = slices.DeleteFunc(v.waiting, func(other *visit) bool { return other == leaving })
}

// closeAll is for a runner that's stopping, which mustn't wait for a stranger to agree on TLS.
func (v *visitors) closeAll() {
	v.mu.Lock()
	defer v.mu.Unlock()
	for len(v.waiting) > 0 {
		v.expel(0)
	}
}

func addressOf(conn net.Conn) netip.Addr {
	if address, ok := conn.RemoteAddr().(*net.TCPAddr); ok {
		return address.AddrPort().Addr().Unmap()
	}
	return netip.Addr{}
}

// ServeNetwork serves a connection from the network, and returns at once.
func (s *Server) ServeNetwork(conn net.Conn) {
	s.mu.Lock()
	defer s.mu.Unlock()
	own := s.identity.Load()
	if s.stopping || own == nil {
		_ = conn.Close()
		return
	}
	arrived := s.visitors.enter(conn)
	s.running.Go(func() {
		defer s.visitors.leave(arrived)
		secured := tls.Server(conn, own.TLS())
		// Closing the connection, as its timer does, ends this too.
		if err := secured.HandshakeContext(context.Background()); err != nil {
			s.Log.Info("a connection from the network didn't agree on TLS")
			_ = conn.Close()
			return
		}
		client := newConnection(s, secured, waitingForVisitorAtMost)
		client.visit = arrived
		if !s.add(client) {
			_ = conn.Close()
			return
		}
		client.serve()
		s.remove(client)
		if client.signedIn.Load() {
			s.Devices.Seen(arrived.device)
		}
	})
}
