// Package identity is the runner's own key, which devices pin when they pair, and the certificate it
// proves that key with (Protocol/spec.md §4).
package identity

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"errors"
	"fmt"
	"math/big"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/secrets"
)

const keyName = "runner"

// Identity is the runner's key and its certificate.
type Identity struct {
	// KeyHash is what devices pin.
	KeyHash     string
	certificate tls.Certificate
}

// Load reads the runner's key, and makes one only when there's none. One that can't be read is an
// error, since a new one in its place would lock out every paired device.
func Load(store secrets.Store) (*Identity, error) {
	encoded, err := store.Load(keyName)
	if errors.Is(err, secrets.ErrNone) {
		return create(store)
	}
	if err != nil {
		return nil, fmt.Errorf("reading the runner's key: %w", err)
	}
	parsed, err := x509.ParsePKCS8PrivateKey(encoded)
	if err != nil {
		return nil, errors.New("the runner's key is damaged")
	}
	key, ok := parsed.(*ecdsa.PrivateKey)
	if !ok || key.Curve != elliptic.P256() {
		return nil, errors.New("the runner's key is of the wrong kind")
	}
	return identify(key)
}

func create(store secrets.Store) (*Identity, error) {
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return nil, fmt.Errorf("making the runner's key: %w", err)
	}
	encoded, err := x509.MarshalPKCS8PrivateKey(key)
	if err != nil {
		return nil, fmt.Errorf("encoding the runner's key: %w", err)
	}
	if err := store.Save(keyName, encoded); err != nil {
		return nil, fmt.Errorf("keeping the runner's key: %w", err)
	}
	return identify(key)
}

// identify makes a new certificate at each start, since devices look only at its key.
func identify(key *ecdsa.PrivateKey) (*Identity, error) {
	public, err := key.PublicKey.Bytes()
	if err != nil {
		return nil, fmt.Errorf("encoding the runner's public key: %w", err)
	}
	serial, err := rand.Int(rand.Reader, new(big.Int).Lsh(big.NewInt(1), 127))
	if err != nil {
		return nil, fmt.Errorf("numbering the runner's certificate: %w", err)
	}
	now := time.Now()
	template := &x509.Certificate{
		SerialNumber: serial,
		// Anyone who connects can read it, so it doesn't name the computer.
		Subject:     pkix.Name{CommonName: "Transom runner"},
		NotBefore:   now.Add(-24 * time.Hour),
		NotAfter:    now.AddDate(10, 0, 0),
		KeyUsage:    x509.KeyUsageDigitalSignature,
		ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
	}
	certificate, err := x509.CreateCertificate(rand.Reader, template, template, &key.PublicKey, key)
	if err != nil {
		return nil, fmt.Errorf("making the runner's certificate: %w", err)
	}
	return &Identity{
		KeyHash:     protocol.KeyHash(public),
		certificate: tls.Certificate{Certificate: [][]byte{certificate}, PrivateKey: key},
	}, nil
}

// TLS is how the runner serves a device.
func (i *Identity) TLS() *tls.Config {
	return &tls.Config{
		MinVersion:   tls.VersionTLS13,
		Certificates: []tls.Certificate{i.certificate},
		// A resumed session wouldn't show the certificate again, and so wouldn't check the pin.
		SessionTicketsDisabled: true,
	}
}
