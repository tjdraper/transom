package command

import (
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"crypto/tls"
	"crypto/x509"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"github.com/tjdraper/transom/Runner/internal/client"
	"github.com/tjdraper/transom/Runner/internal/privatefiles"
	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// reachedWithin is how long finding a paired runner and asking it something can take.
const reachedWithin = 15 * time.Second

var (
	errWrongKey    = errors.New("another computer answered at that address, or the runner has a new key. Pair with it again")
	errUnreachable = errors.New("the runner can't be reached")
)

// pairedRunner is a runner this computer can connect to. Its key is with the other secrets.
type pairedRunner struct {
	Name      string   `json:"name"`
	Addresses []string `json:"addresses"`
	KeyHash   string   `json:"keyHash"`
	DeviceID  string   `json:"deviceId"`
}

type pairedFile struct {
	Runners []pairedRunner `json:"runners"`
}

// Pair pairs this computer with another's runner, by the code shown there.
func (c Command) Pair(ctx context.Context, text string) (string, error) {
	code, err := protocol.DecodePairingCode(text)
	if err != nil {
		return "", errors.New("that isn't a whole pairing code")
	}
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return "", fmt.Errorf("making a key: %w", err)
	}
	public, err := key.PublicKey.Bytes()
	if err != nil {
		return "", fmt.Errorf("making a key: %w", err)
	}
	private, err := x509.MarshalPKCS8PrivateKey(key)
	if err != nil {
		return "", fmt.Errorf("making a key: %w", err)
	}

	ctx, cancel := context.WithTimeout(ctx, reachedWithin)
	defer cancel()
	conn, err := dial(ctx, code.Addresses, code.KeyHash)
	if err != nil {
		return "", err
	}
	identity := &client.Identity{KeyHash: code.KeyHash, Sign: signer(key)}
	runner := converse(conn, client.Options{Client: c.Client, Interactive: c.Terminal.IsInteractive(), Identity: identity})
	defer runner.close()
	var paired protocol.PairResult
	if err := runner.ask(ctx, "pairing/pair", protocol.Pair{
		Token:     code.Token,
		Device:    protocol.NewDevice{Name: c.Name, Kind: c.Client.Kind, Platform: c.Client.Platform},
		PublicKey: base64.StdEncoding.EncodeToString(public),
	}, &paired); err != nil {
		var refusal *protocol.Error
		if errors.As(err, &refusal) && refusal.Code == protocol.CodePairingRefused {
			return "", errors.New("the runner refused the code. It may have expired, or been used already. Get another")
		}
		return "", err
	}
	added := pairedRunner{Name: code.Name, Addresses: code.Addresses, KeyHash: code.KeyHash, DeviceID: paired.DeviceID}
	if err := c.keep(added, private); err != nil {
		return "", fmt.Errorf("the runner paired this computer, but that couldn't be kept here, so revoke it there: %w", err)
	}
	return fmt.Sprintf("This computer is paired with %s.\n", plain(code.Name)), nil
}

func (c Command) keep(added pairedRunner, key []byte) error {
	if err := os.MkdirAll(c.Folder, 0o700); err != nil {
		return errors.New("the folder for paired runners can't be made")
	}
	kept, err := c.paired()
	if err != nil {
		return err
	}
	if err := c.Secrets.Save(secretName(added.KeyHash), key); err != nil {
		return err //nolint:wrapcheck // It says what failed.
	}
	kept = slices.DeleteFunc(kept, func(other pairedRunner) bool { return other.KeyHash == added.KeyHash })
	return c.write(append(kept, added))
}

func (c Command) file() string {
	return filepath.Join(c.Folder, "paired-runners.json")
}

func (c Command) paired() ([]pairedRunner, error) {
	file, _, err := privatefiles.ReadJSON[pairedFile](c.file())
	if err != nil {
		return nil, fmt.Errorf("reading the paired runners: %w", err)
	}
	return file.Runners, nil
}

func (c Command) write(runners []pairedRunner) error {
	if err := privatefiles.WriteJSON(c.file(), pairedFile{Runners: runners}); err != nil {
		return fmt.Errorf("writing the paired runners: %w", err)
	}
	return nil
}

// Runners describes the runners this computer is paired with.
func (c Command) Runners() (string, error) {
	kept, err := c.paired()
	if err != nil {
		return "", err
	}
	if len(kept) == 0 {
		return "This computer isn't paired with another's runner.\n", nil
	}
	var text strings.Builder
	for _, runner := range kept {
		_, _ = fmt.Fprintf(&text, "%s  %s\n", plain(runner.Name), plain(strings.Join(runner.Addresses, ", ")))
	}
	return text.String(), nil
}

// Forget removes a paired runner here. The runner still has this computer, until it's revoked there.
func (c Command) Forget(name string) (string, error) {
	found, err := c.find(name)
	if err != nil {
		return "", err
	}
	kept, err := c.paired()
	if err != nil {
		return "", err
	}
	if err := c.write(slices.DeleteFunc(kept, func(other pairedRunner) bool { return other.KeyHash == found.KeyHash })); err != nil {
		return "", err
	}
	if err := c.Secrets.Delete(secretName(found.KeyHash)); err != nil {
		return "", err //nolint:wrapcheck // It says what failed.
	}
	return fmt.Sprintf("This computer has forgotten %s. To take its access away too, revoke it there.\n", plain(found.Name)), nil
}

// find takes a runner's name, or one of its addresses when several have that name.
func (c Command) find(name string) (pairedRunner, error) {
	kept, err := c.paired()
	if err != nil {
		return pairedRunner{}, err
	}
	var found []pairedRunner
	for _, runner := range kept {
		if strings.EqualFold(runner.Name, name) || slices.Contains(runner.Addresses, name) {
			found = append(found, runner)
		}
	}
	switch len(found) {
	case 0:
		return pairedRunner{}, errors.New("this computer isn't paired with a runner of that name. `transom runners` lists them")
	case 1:
		return found[0], nil
	default:
		return pairedRunner{}, errors.New("more than one paired runner has that name. Give its address, which `transom runners` lists")
	}
}

// reach connects to a paired runner. The conversation signs in by itself.
func (c Command) reach(ctx context.Context, name string) (*conversation, error) {
	runner, err := c.find(name)
	if err != nil {
		return nil, err
	}
	encoded, err := c.Secrets.Load(secretName(runner.KeyHash))
	if err != nil {
		return nil, fmt.Errorf("reading this computer's key for the runner: %w", err)
	}
	parsed, err := x509.ParsePKCS8PrivateKey(encoded)
	key, ok := parsed.(*ecdsa.PrivateKey)
	if err != nil || !ok {
		return nil, errors.New("this computer's key for the runner is damaged. Pair with it again")
	}
	conn, err := dial(ctx, runner.Addresses, runner.KeyHash)
	if err != nil {
		return nil, err
	}
	return converse(conn, client.Options{
		Client: c.Client, Interactive: c.Terminal.IsInteractive(),
		Identity: &client.Identity{DeviceID: runner.DeviceID, KeyHash: runner.KeyHash, Sign: signer(key)},
	}), nil
}

func refusedHere(err error) error {
	var refusal *protocol.Error
	if errors.As(err, &refusal) && refusal.Code == protocol.CodeSignInFailed {
		return errors.New("the runner refused this computer. It was probably revoked there. Pair with it again")
	}
	return err
}

func signer(key *ecdsa.PrivateKey) func([]byte) (string, error) {
	return func(text []byte) (string, error) {
		hash := sha256.Sum256(text)
		signature, err := ecdsa.SignASN1(rand.Reader, key, hash[:])
		return base64.StdEncoding.EncodeToString(signature), err //nolint:wrapcheck // The session says what failed.
	}
}

// secretName is safe as a file's name, which base64 isn't.
func secretName(keyHash string) string {
	hash := sha256.Sum256([]byte(keyHash))
	return "paired-" + hex.EncodeToString(hash[:16])
}

// dial tries every address at once, and takes the first that answers with the pinned key.
func dial(ctx context.Context, addresses []string, keyHash string) (net.Conn, error) {
	dialing, cancel := context.WithCancel(ctx)
	type attempt struct {
		conn net.Conn
		err  error
	}
	attempts := make(chan attempt, len(addresses))
	for _, address := range addresses {
		go func() {
			conn, err := (&tls.Dialer{Config: pinned(keyHash)}).DialContext(dialing, "tcp", address)
			attempts <- attempt{conn: conn, err: err}
		}()
	}
	failure := errUnreachable
	for left := len(addresses); left > 0; left-- {
		tried := <-attempts
		if tried.err == nil {
			go func() {
				defer cancel()
				for range left - 1 {
					if late := <-attempts; late.err == nil {
						_ = late.conn.Close()
					}
				}
			}()
			return tried.conn, nil
		}
		if errors.Is(tried.err, errWrongKey) {
			failure = errWrongKey
		}
	}
	cancel()
	return nil, failure
}

// pinned accepts only the runner's own key, whatever else its certificate says. The check comes before
// anything is sent.
func pinned(keyHash string) *tls.Config {
	return &tls.Config{
		MinVersion: tls.VersionTLS13,
		// VerifyConnection is the whole check, since a certificate the runner made itself has no chain.
		InsecureSkipVerify: true, //nolint:gosec // G402: the same.
		VerifyConnection: func(state tls.ConnectionState) error {
			if len(state.PeerCertificates) == 0 {
				return errWrongKey
			}
			key, ok := state.PeerCertificates[0].PublicKey.(*ecdsa.PublicKey)
			if !ok {
				return errWrongKey
			}
			public, err := key.Bytes()
			if err != nil || subtle.ConstantTimeCompare([]byte(protocol.KeyHash(public)), []byte(keyHash)) != 1 {
				return errWrongKey
			}
			return nil
		},
	}
}
