package connections

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"io"
	"net"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/identity"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/secrets"
)

func keyHashIn(t *testing.T, folder string) string {
	t.Helper()
	own, err := identity.Load(secrets.Files{Folder: filepath.Join(folder, "keys")})
	must(t, err)
	return own.KeyHash
}

// listens turns on an address on this computer that nothing else uses.
func (r runningServer) listens(t *testing.T) string {
	t.Helper()
	local := r.asking(t)
	defer func() { _ = local.conn.Close() }()
	for range 10 {
		free, err := (&net.ListenConfig{}).Listen(t.Context(), "tcp4", "127.0.0.1:0")
		must(t, err)
		address := free.Addr().String()
		must(t, free.Close())
		asked[protocol.Empty](local, "runner/setListeners", protocol.SetListeners{Addresses: []string{address}, ByPerson: true})
		// Another program can take the port in between.
		if asked[protocol.Status](local, "runner/status", protocol.Empty{}).Listeners[0].State == "listening" {
			return address
		}
	}
	t.Fatal("no port was free")
	return ""
}

func dial(t *testing.T, address string) testClient {
	t.Helper()
	//nolint:gosec // G402: what the certificate says is checked in a test of its own.
	conn, err := (&tls.Dialer{Config: &tls.Config{InsecureSkipVerify: true}}).DialContext(t.Context(), "tcp", address)
	must(t, err)
	t.Cleanup(func() { _ = conn.Close() })
	must(t, conn.SetDeadline(time.Now().Add(10*time.Second)))
	return testClient{t: t, conn: conn}
}

// visitor is a connection from the network that has said hello.
type visitor struct {
	*asking

	nonce string
}

func visits(t *testing.T, address string) visitor {
	t.Helper()
	client := dial(t, address)
	client.send(hello)
	var result protocol.HelloResult
	must(t, json.Unmarshal(client.receive().Result, &result))
	return visitor{asking: &asking{testClient: client, next: 1}, nonce: result.Nonce}
}

type testDevice struct {
	id      string
	key     *ecdsa.PrivateKey
	keyHash string
}

func newTestDevice(t *testing.T, server runningServer) *testDevice {
	t.Helper()
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	must(t, err)
	return &testDevice{key: key, keyHash: keyHashIn(t, server.folder)}
}

func (d *testDevice) publicKey(t *testing.T) string {
	t.Helper()
	public, err := d.key.PublicKey.Bytes()
	must(t, err)
	return base64.StdEncoding.EncodeToString(public)
}

func (d *testDevice) sign(t *testing.T, nonce string) protocol.SignIn {
	t.Helper()
	hash := sha256.Sum256(protocol.SignInText(d.keyHash, d.id, nonce))
	signature, err := ecdsa.SignASN1(rand.Reader, d.key, hash[:])
	must(t, err)
	return protocol.SignIn{DeviceID: d.id, Signature: base64.StdEncoding.EncodeToString(signature)}
}

func (d *testDevice) signsIn(t *testing.T, address string) *asking {
	t.Helper()
	client := visits(t, address)
	asked[protocol.SignInResult](client.asking, "auth/signIn", d.sign(t, client.nonce))
	return client.asking
}

func (d *testDevice) pairing(t *testing.T, token string) protocol.Pair {
	t.Helper()
	return protocol.Pair{
		Token: token, Device: protocol.NewDevice{Name: "Laptop", Kind: "app", Platform: "linux"}, PublicKey: d.publicKey(t),
	}
}

func opens(t *testing.T, local *asking) (protocol.OpenPairingResult, protocol.PairingCode) {
	t.Helper()
	opened := asked[protocol.OpenPairingResult](local, "pairing/open", protocol.OpenPairing{
		Presence: protocol.Presence{Kind: "accountPassword", Password: rightPassword}, ByPerson: true,
	})
	code, err := protocol.DecodePairingCode(opened.Code)
	must(t, err)
	return opened, code
}

func (r runningServer) pairs(t *testing.T, address string) *testDevice {
	t.Helper()
	local := r.asking(t)
	_, code := opens(t, local)
	device := newTestDevice(t, r)
	device.id = asked[protocol.PairResult](visits(t, address).asking, "pairing/pair", device.pairing(t, code.Token)).DeviceID
	return device
}

func refused(t *testing.T, refusal *protocol.Error, code protocol.Code) {
	t.Helper()
	if refusal == nil || refusal.Code != code {
		t.Errorf("got %v, want %v", refusal, code)
	}
}

func TestADevicePairsSignsInAndIsRevoked(t *testing.T) {
	t.Parallel()
	// Arrange
	server := start(t, nil)
	address := server.listens(t)
	local := server.asking(t)
	device := newTestDevice(t, server)

	// Act
	opened, code := opens(t, local)
	client := visits(t, address)
	device.id = asked[protocol.PairResult](client.asking, "pairing/pair", device.pairing(t, code.Token)).DeviceID
	completed := hear(local, "pairing/completed", func(protocol.PairingCompleted) bool { return true })
	signedIn := asked[protocol.SignInResult](client.asking, "auth/signIn", device.sign(t, client.nonce))
	list := asked[protocol.DeviceList](client.asking, "devices/list", protocol.Empty{})
	again := device.signsIn(t, address)
	asked[protocol.Empty](local, "devices/revoke", protocol.RevokeDevice{DeviceID: device.id})

	// Assert
	if code.KeyHash != device.keyHash || code.Addresses[0] != address || code.Name != "Desk" || time.Until(code.ExpiresAt) > 5*time.Minute {
		t.Errorf("the code holds %+v", code)
	}
	if completed.PairingID != opened.PairingID || completed.Device.DeviceID != device.id || completed.Device.Name != "Laptop" {
		t.Errorf("whoever opened the window heard %+v", completed)
	}
	if signedIn.Runner.Name != "Desk" || len(list.Devices) != 1 || !list.Devices[0].Current {
		t.Errorf("signed in to %+v, with devices %+v", signedIn, list)
	}
	for _, connection := range []*asking{client.asking, again} {
		if closing := connection.receive(); string(closing.Params) != `{"reason":"revoked"}` {
			t.Errorf("once revoked, got %+v", closing)
		}
		connection.expectClosed()
	}
	after := visits(t, address)
	_, refusal := ask[protocol.SignInResult](after.asking, "auth/signIn", device.sign(t, after.nonce))
	refused(t, refusal, protocol.CodeSignInFailed)
	after.expectClosed()
	if left := asked[protocol.DeviceList](local, "devices/list", protocol.Empty{}); len(left.Devices) != 0 {
		t.Errorf("still paired: %+v", left)
	}
	_, refusal = ask[protocol.Empty](local, "devices/revoke", protocol.RevokeDevice{DeviceID: device.id})
	refused(t, refusal, protocol.CodeNotFound)
}

func TestBeforeSigningInADeviceReachesNothing(t *testing.T) {
	t.Parallel()
	// Arrange
	server := start(t, nil)
	client := visits(t, server.listens(t))

	// Act and Assert
	for _, message := range protocol.Messages {
		if message.Notification || message.BeforeSignIn {
			continue
		}
		// Parameters of the wrong kind would be refused as that, if they were read.
		_, refusal := ask[protocol.Empty](client.asking, message.Method, []int{1})
		refused(t, refusal, protocol.CodeUnauthenticated)
	}
	_, refusal := ask[protocol.Empty](client.asking, "made/up", protocol.Empty{})
	refused(t, refusal, protocol.CodeUnauthenticated)
	asked[protocol.Empty](client.asking, "health", protocol.Empty{})
}

func TestAStrangerIsToldNothingOfTheRunner(t *testing.T) {
	t.Parallel()
	// Arrange
	server := start(t, nil)
	address := server.listens(t)
	client := dial(t, address)

	// Act
	client.send(hello)
	greeting := client.receive()
	local := server.asking(t)
	asked[protocol.AddProjectResult](local, "projects/add", protocol.Path{Path: folderOf(t)})
	hear(local, "projects/changed", func(protocol.ProjectList) bool { return true })
	client.send(`{"jsonrpc":"2.0","id":2,"method":"health"}`)
	next := client.receive()

	// Assert
	var result map[string]any
	must(t, json.Unmarshal(greeting.Result, &result))
	if result["signedIn"] != false || result["runner"] != nil || result["nonce"] == "" || len(result) != 4 {
		t.Errorf("hello got %s", greeting.Result)
	}
	if next.ID == nil {
		t.Errorf("it was sent %+v", next)
	}
	secured, ok := client.conn.(*tls.Conn)
	if !ok {
		t.Fatal("the connection isn't TLS")
	}
	if certificate := secured.ConnectionState().PeerCertificates[0]; certificate.Subject.CommonName != "Transom runner" ||
		len(certificate.DNSNames)+len(certificate.IPAddresses) != 0 {
		t.Errorf("the certificate names %v", certificate.Subject)
	}
}

func TestOnlyAGoodSignatureOnThisConnectionSignsIn(t *testing.T) {
	t.Parallel()
	server := start(t, nil)
	address := server.listens(t)
	device := server.pairs(t, address)
	stranger := newTestDevice(t, server)
	first := visits(t, address)
	replayed := device.sign(t, first.nonce)
	asked[protocol.SignInResult](first.asking, "auth/signIn", replayed)
	tests := map[string]func(nonce string) protocol.SignIn{
		"a replayed signature": func(string) protocol.SignIn { return replayed },
		"another's signature": func(nonce string) protocol.SignIn {
			stranger.id = device.id
			return stranger.sign(t, nonce)
		},
		"a signature for another runner": func(nonce string) protocol.SignIn {
			other := *device
			other.keyHash = base64.StdEncoding.EncodeToString(make([]byte, 32))
			return other.sign(t, nonce)
		},
		"one that isn't base64": func(string) protocol.SignIn { return protocol.SignIn{DeviceID: device.id, Signature: "!"} },
	}
	for name, sign := range tests {
		t.Run(name, func(t *testing.T) {
			// Arrange
			client := visits(t, address)

			// Act
			_, refusal := ask[protocol.SignInResult](client.asking, "auth/signIn", sign(client.nonce))

			// Assert
			refused(t, refusal, protocol.CodeSignInFailed)
			client.expectClosed()
		})
	}
}

func TestTooManyFailuresLimitTheAddressButNeverAPairedDevice(t *testing.T) {
	t.Parallel()
	// Arrange
	server := start(t, nil)
	address := server.listens(t)
	device := server.pairs(t, address)
	fails := func(id string) *protocol.Error {
		client := visits(t, address)
		_, refusal := ask[protocol.SignInResult](client.asking, "auth/signIn", protocol.SignIn{DeviceID: id})
		client.expectClosed()
		return refusal
	}

	// Act
	for i := range 5 {
		refused(t, fails([]string{device.id, "d_unknown"}[i%2]), protocol.CodeSignInFailed)
	}
	unknown, known := fails("d_another"), fails(device.id)
	_, code := opens(t, server.asking(t))
	client := visits(t, address)
	_, pairing := ask[protocol.PairResult](client.asking, "pairing/pair", newTestDevice(t, server).pairing(t, code.Token))

	// Assert
	for _, refusal := range []*protocol.Error{unknown, known, pairing} {
		refused(t, refusal, protocol.CodeRateLimited)
		if refusal != nil && !strings.Contains(string(refusal.Data), "retryAfter") {
			t.Errorf("got %s", refusal.Data)
		}
	}
	asked[protocol.Empty](device.signsIn(t, address), "ping", protocol.Empty{})
}

func TestATokenThatDoesNotFitIsRefused(t *testing.T) {
	t.Parallel()
	// Arrange
	server := start(t, nil)
	address := server.listens(t)
	local := server.asking(t)
	pairs := func(token string) *protocol.Error {
		_, refusal := ask[protocol.PairResult](visits(t, address).asking, "pairing/pair", newTestDevice(t, server).pairing(t, token))
		return refusal
	}

	// Act
	unopened := pairs("")
	_, used := opens(t, local)
	wrong, right, again := pairs("wrong"), pairs(used.Token), pairs(used.Token)
	opened, closed := opens(t, local)
	asked[protocol.Empty](local, "pairing/close", protocol.ClosePairing{PairingID: opened.PairingID})
	afterClosing := pairs(closed.Token)
	_, left := opens(t, local)
	_ = local.conn.Close()
	time.Sleep(50 * time.Millisecond)
	afterLeaving := pairs(left.Token)

	// Assert
	if right != nil {
		t.Errorf("the right token got %v", right)
	}
	for _, refusal := range []*protocol.Error{unopened, wrong, again, afterClosing, afterLeaving} {
		refused(t, refusal, protocol.CodePairingRefused)
	}
}

func TestADeviceThatDescribesItselfWronglyCanTryAgain(t *testing.T) {
	t.Parallel()
	// Arrange
	server := start(t, nil)
	client := visits(t, server.listens(t))
	device := newTestDevice(t, server)
	_, code := opens(t, server.asking(t))
	changes := map[string]func(*protocol.Pair){
		"no key":                     func(p *protocol.Pair) { p.PublicKey = "" },
		"a key that isn't one":       func(p *protocol.Pair) { p.PublicKey = base64.StdEncoding.EncodeToString(make([]byte, 65)) },
		"no name":                    func(p *protocol.Pair) { p.Device.Name = " " },
		"a long name":                func(p *protocol.Pair) { p.Device.Name = strings.Repeat("x", 101) },
		"a name that moves a cursor": func(p *protocol.Pair) { p.Device.Name = "Laptop\x1b[2J" },
		"a name written backwards":   func(p *protocol.Pair) { p.Device.Name = "Laptop\u202e" },
	}

	// Act and Assert
	for name, change := range changes {
		wrong := device.pairing(t, code.Token)
		change(&wrong)
		_, refusal := ask[protocol.PairResult](client.asking, "pairing/pair", wrong)
		if refusal == nil || refusal.Code != protocol.CodeInvalidParams {
			t.Errorf("%s got %v", name, refusal)
		}
	}
	asked[protocol.PairResult](client.asking, "pairing/pair", device.pairing(t, code.Token))
}

func TestAWindowOpensOnlyForAPersonAtThisComputer(t *testing.T) {
	t.Parallel()
	proof := protocol.Presence{Kind: "accountPassword", Password: rightPassword}
	server := start(t, nil)
	quiet := server.asking(t)
	_, unheard := ask[protocol.OpenPairingResult](quiet, "pairing/open", protocol.OpenPairing{Presence: proof, ByPerson: true})
	refused(t, unheard, protocol.CodeNotListening)
	address := server.listens(t)
	script := server.connect(t)
	script.send(strings.Replace(hello, `"interactive":true`, `"interactive":false`, 1))
	script.receive()
	device := server.pairs(t, address).signsIn(t, address)
	tests := map[string]struct {
		client *asking
		method string
		params any
		code   protocol.Code
	}{
		"a wrong password": {
			quiet, "pairing/open", protocol.OpenPairing{Presence: protocol.Presence{Kind: "accountPassword"}, ByPerson: true},
			protocol.CodePresenceFailed,
		},
		"nobody chose it":        {quiet, "pairing/open", protocol.OpenPairing{Presence: proof}, protocol.CodeNeedsPerson},
		"nobody chose addresses": {quiet, "runner/setListeners", protocol.SetListeners{}, protocol.CodeNeedsPerson},
		"a script": {
			&asking{testClient: script, next: 1}, "pairing/open", protocol.OpenPairing{Presence: proof, ByPerson: true},
			protocol.CodeNeedsPerson,
		},
		"a script choosing addresses": {
			&asking{testClient: script, next: 2}, "runner/setListeners", protocol.SetListeners{ByPerson: true}, protocol.CodeNeedsPerson,
		},
		"a paired device":             {device, "pairing/open", protocol.OpenPairing{Presence: proof, ByPerson: true}, protocol.CodeLocalOnly},
		"a paired device closing one": {device, "pairing/close", protocol.ClosePairing{}, protocol.CodeLocalOnly},
		"a paired device changing the password": {
			device, "pairing/setPassword", protocol.SetPairingPassword{Old: rightPassword, New: "another one"}, protocol.CodeLocalOnly,
		},
		"a paired device's unread parameters": {device, "pairing/open", []int{1}, protocol.CodeLocalOnly},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			_, refusal := ask[protocol.Empty](test.client, test.method, test.params)
			refused(t, refusal, test.code)
		})
	}
}

func TestOnlyTLS13IsSpoken(t *testing.T) {
	t.Parallel()
	// Arrange
	address := start(t, nil).listens(t)

	// Act
	plain, err := (&net.Dialer{}).DialContext(t.Context(), "tcp", address)
	must(t, err)
	defer func() { _ = plain.Close() }()
	must(t, plain.SetDeadline(time.Now().Add(10*time.Second)))
	must(t, protocol.WriteMessage(plain, []byte(hello)))
	answer, _ := io.ReadAll(plain)
	//nolint:gosec // G402: what has to be refused.
	older := &tls.Config{InsecureSkipVerify: true, MaxVersion: tls.VersionTLS12}
	_, olderErr := (&tls.Dialer{Config: older}).DialContext(t.Context(), "tcp", address)

	// Assert
	if strings.Contains(string(answer), "protocol") && strings.Contains(string(answer), "nonce") {
		t.Errorf("a plain connection got %q", answer)
	}
	if olderErr == nil {
		t.Error("TLS 1.2 was accepted")
	}
}

// sessions counts what a client is given to resume with.
type sessions struct{ count int }

func (*sessions) Get(string) (*tls.ClientSessionState, bool) { return nil, false }

func (s *sessions) Put(_ string, state *tls.ClientSessionState) {
	if state != nil {
		s.count++
	}
}

func TestASessionCannotBeResumed(t *testing.T) {
	t.Parallel()
	// Arrange
	address := start(t, nil).listens(t)
	var kept sessions
	//nolint:gosec // G402: the certificate isn't what this is about.
	config := &tls.Config{InsecureSkipVerify: true, ClientSessionCache: &kept, ServerName: "desk"}

	// Act
	conn, err := (&tls.Dialer{Config: config}).DialContext(t.Context(), "tcp", address)
	must(t, err)
	defer func() { _ = conn.Close() }()
	client := testClient{t: t, conn: conn}
	client.send(hello)
	client.receive()

	// Assert
	if kept.count != 0 {
		t.Error("the runner offered a session to resume")
	}
}

func TestAMessageOverAStrangersLimitClosesTheConnection(t *testing.T) {
	t.Parallel()
	// Arrange
	server := start(t, nil)
	address := server.listens(t)
	device := server.pairs(t, address)
	large := `{"jsonrpc":"2.0","id":2,"method":"ping","params":{"x":"` + strings.Repeat("x", 64<<10) + `"}}`
	stranger, signedIn := visits(t, address), device.signsIn(t, address)

	// Act
	// Only its length, since the runner closes the connection without reading the rest.
	_, err := stranger.conn.Write([]byte{0x00, 0x01, 0x00, 0x01})
	must(t, err)
	signedIn.send(large)

	// Assert
	stranger.expectClosed()
	if answer := signedIn.receive(); answer.IsRefused() {
		t.Errorf("once signed in, got %v", answer.Error)
	}
}

func TestAConnectionThatNeverSignsInIsClosed(t *testing.T) {
	// Arrange
	server := start(t, func(s *Server) { s.visitors.signingInTakes = 300 * time.Millisecond })
	address := server.listens(t)
	device := server.pairs(t, address)
	silent, err := (&net.Dialer{}).DialContext(t.Context(), "tcp", address)
	must(t, err)
	defer func() { _ = silent.Close() }()
	must(t, silent.SetDeadline(time.Now().Add(10*time.Second)))
	signedIn, greeted := device.signsIn(t, address), visits(t, address)

	// Act
	started := time.Now()

	// Assert
	greeted.expectClosed()
	testClient{t: t, conn: silent}.expectClosed()
	if took := time.Since(started); took > 5*time.Second {
		t.Errorf("it took %v", took)
	}
	asked[protocol.Empty](signedIn, "ping", protocol.Empty{})
}

func TestTheOldestStrangerMakesRoom(t *testing.T) {
	t.Parallel()
	// Arrange
	server := start(t, nil)
	address := server.listens(t)
	device := server.pairs(t, address)
	signedIn := device.signsIn(t, address)
	waiting := make([]visitor, 0, visitorsAtMostPerHost)
	for range visitorsAtMostPerHost {
		waiting = append(waiting, visits(t, address))
	}

	// Act
	next := visits(t, address)

	// Assert
	waiting[0].expectClosed()
	for _, client := range []*asking{waiting[1].asking, next.asking} {
		asked[protocol.Empty](client, "health", protocol.Empty{})
	}
	asked[protocol.Empty](signedIn, "ping", protocol.Empty{})
}

func TestStoppingDoesNotWaitForAStranger(t *testing.T) {
	t.Parallel()
	// Arrange
	server := start(t, nil)
	silent, err := (&net.Dialer{}).DialContext(t.Context(), "tcp", server.listens(t))
	must(t, err)
	defer func() { _ = silent.Close() }()
	time.Sleep(50 * time.Millisecond)

	// Act
	server.stop()

	// Assert
	select {
	case err := <-server.done:
		must(t, err)
	case <-time.After(5 * time.Second):
		t.Error("the runner is still waiting")
	}
}

func TestAnotherDeviceSeesWhoChangedADocument(t *testing.T) {
	t.Parallel()
	// Arrange
	server := start(t, nil)
	address := server.listens(t)
	path := filepath.Join(folderOf(t), "notes.txt")
	write(t, path, "one\n")
	local, device := server.asking(t), server.pairs(t, address).signsIn(t, address)
	asked[protocol.OpenDocumentResult](local, "document/open", protocol.OpenDocument{Path: path})
	opened := asked[protocol.OpenDocumentResult](device, "document/open", protocol.OpenDocument{Path: path})

	// Act
	asked[protocol.EditDocumentResult](device, "document/edit", protocol.EditDocument{
		DocumentID: opened.DocumentID, Version: opened.Version, EditID: "e_1", Changes: []protocol.Change{{Start: 3, End: 3, Text: "!"}},
	})

	// Assert
	changed := hear(local, "document/changed", func(protocol.DocumentChanged) bool { return true })
	if changed.By.Name != "Laptop" {
		t.Errorf("it was changed by %+v", changed.By)
	}
}

func TestTheCertificateHasTheKeyInTheCode(t *testing.T) {
	t.Parallel()
	// Arrange
	server := start(t, nil)
	client := dial(t, server.listens(t))
	secured, ok := client.conn.(*tls.Conn)
	if !ok {
		t.Fatal("the connection isn't TLS")
	}

	// Act
	key, ok := secured.ConnectionState().PeerCertificates[0].PublicKey.(*ecdsa.PublicKey)

	// Assert
	if !ok || secured.ConnectionState().PeerCertificates[0].PublicKeyAlgorithm != x509.ECDSA {
		t.Fatal("the certificate has another kind of key")
	}
	public, err := key.Bytes()
	must(t, err)
	if protocol.KeyHash(public) != keyHashIn(t, server.folder) {
		t.Error("the certificate has another key")
	}
}

// from is a connection from a made-up address.
type from struct {
	net.Conn

	address  net.Addr
	isClosed bool
}

func (f *from) RemoteAddr() net.Addr { return f.address }

func (f *from) Close() error {
	f.isClosed = true
	return nil
}

func TestStrangersFromManyAddressesAreBounded(t *testing.T) {
	t.Parallel()
	// Arrange
	strangers := visitors{signingInTakes: time.Hour}
	t.Cleanup(strangers.closeAll)
	first := &from{address: &net.TCPAddr{IP: net.IPv4(192, 0, 2, 0)}}
	strangers.enter(first)
	for i := range visitorsAtMost - 1 {
		strangers.enter(&from{address: &net.TCPAddr{IP: net.IPv4(192, 0, 2, byte(i+1))}})
	}
	wasClosed := first.isClosed

	// Act
	strangers.enter(&from{address: &net.TCPAddr{IP: net.IPv4(198, 51, 100, 1)}})

	// Assert
	if wasClosed || !first.isClosed || len(strangers.waiting) != visitorsAtMost {
		t.Errorf("the first was closed early: %v, and then: %v, with %d waiting", wasClosed, first.isClosed, len(strangers.waiting))
	}
}
