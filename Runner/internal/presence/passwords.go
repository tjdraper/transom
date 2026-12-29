// Package presence proves that a person is at the runner's computer (Protocol/spec.md §5).
package presence

import (
	"context"
	"crypto/rand"
	"crypto/subtle"
	"errors"
	"fmt"
	"log/slog"
	"path/filepath"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"golang.org/x/crypto/scrypt"

	"github.com/tjdraper/transom/Runner/internal/limiting"
	"github.com/tjdraper/transom/Runner/internal/privatefiles"
	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// The kinds of proof, as §5 of the spec lists them.
const (
	System          = "system"
	AccountPassword = "accountPassword"
	PairingPassword = "pairingPassword"
)

const (
	shortestPassword = 8
	// longestPassword is the most PAM takes.
	longestPassword = 512

	// checkingTakes is the longest a password can take to check.
	checkingTakes = 10 * time.Second
)

// What scrypt costs: one of the equal choices OWASP gives, and the one that takes 64 MiB, since a
// small server has little memory.
const (
	scryptN = 1 << 16
	scryptR = 8
	scryptP = 2
)

// ErrUnfitPassword is returned for a new pairing password that can't be used.
var ErrUnfitPassword = fmt.Errorf("a pairing password has %d to %d characters", shortestPassword, longestPassword)

// Known is whether an account has a password that Transom can check.
type Known int

// Unknown is for an account the system wouldn't tell about.
const (
	Unknown Known = iota
	HasPassword
	HasNone
)

// Account is the runner's user.
type Account interface {
	Password(ctx context.Context) Known
	// Check reports whether it's the account's password.
	Check(ctx context.Context, password string) (bool, error)
}

// Passwords takes the account's password, or the pairing password when the account has none.
type Passwords struct {
	account Account
	file    string
	log     *slog.Logger
	limiter *limiting.Limiter
	// turn lets one guess at a time through, so several at once can't pass the limit.
	turn chan struct{}
	// scryptN is lower only in tests.
	scryptN int
}

// savedPassword is all that's kept of the pairing password.
type savedPassword struct {
	N    int    `json:"n"`
	R    int    `json:"r"`
	P    int    `json:"p"`
	Salt []byte `json:"salt"`
	Hash []byte `json:"hash"`
}

// NewPasswords keeps the pairing password's hash in the runner's data folder.
func NewPasswords(dataFolder string, account Account, log *slog.Logger) *Passwords {
	return &Passwords{
		account: account, file: filepath.Join(dataFolder, "pairing-password.json"), log: log,
		limiter: limiting.New(), turn: make(chan struct{}, 1), scryptN: scryptN,
	}
}

// Kind asks the system each time, since the account can be given a password later, which is then the
// one to use.
func (p *Passwords) Kind(ctx context.Context) string {
	switch p.account.Password(ctx) {
	case HasPassword:
		return AccountPassword
	case HasNone:
		return PairingPassword
	case Unknown:
	}
	if p.HasChosen() {
		return PairingPassword
	}
	return AccountPassword
}

// Prove checks a password.
func (p *Passwords) Prove(ctx context.Context, given protocol.Presence) *protocol.Error {
	kind := p.Kind(ctx)
	if given.Kind != kind {
		return protocol.PresenceFailed()
	}
	if kind == AccountPassword {
		return p.guess(ctx, func(ctx context.Context) (bool, error) { return p.account.Check(ctx, given.Password) })
	}
	if !p.HasChosen() {
		return protocol.NoPairingPassword()
	}
	return p.guess(ctx, func(context.Context) (bool, error) { return p.isChosen(given.Password) })
}

// Change replaces the pairing password.
func (p *Passwords) Change(ctx context.Context, old, chosen string) *protocol.Error {
	if !p.HasChosen() {
		return protocol.NoPairingPassword()
	}
	if !isFit(chosen) {
		return protocol.InvalidParams()
	}
	if refusal := p.guess(ctx, func(context.Context) (bool, error) { return p.isChosen(old) }); refusal != nil {
		return refusal
	}
	if err := p.Choose(chosen); err != nil {
		p.log.Error("the pairing password couldn't be changed", "error", err)
		return protocol.Failed()
	}
	p.log.Info("the pairing password was changed")
	return nil
}

func (p *Passwords) guess(ctx context.Context, check func(context.Context) (bool, error)) *protocol.Error {
	select {
	case p.turn <- struct{}{}:
		defer func() { <-p.turn }()
	case <-ctx.Done():
		return protocol.Cancelled()
	}
	if wait := p.limiter.Wait(""); wait > 0 {
		p.log.Warn("refused a password without checking it, after too many wrong ones")
		return protocol.RateLimited(wait)
	}
	// Cancelling must not keep a wrong guess from being counted.
	ctx, stop := context.WithTimeout(context.WithoutCancel(ctx), checkingTakes)
	defer stop()
	isRight, err := check(ctx)
	if err != nil {
		p.log.Error("a password couldn't be checked", "error", err)
		return protocol.Failed()
	}
	if !isRight {
		p.limiter.Failed("")
		p.log.Warn("refused a wrong password")
		return protocol.PresenceFailed()
	}
	return nil
}

// HasChosen reports whether there's a pairing password.
func (p *Passwords) HasChosen() bool {
	saved, _, err := privatefiles.ReadJSON[savedPassword](p.file)
	return err == nil && len(saved.Hash) > 0
}

func (p *Passwords) isChosen(password string) (bool, error) {
	saved, _, err := privatefiles.ReadJSON[savedPassword](p.file)
	if err != nil {
		return false, fmt.Errorf("reading the pairing password's hash: %w", err)
	}
	if len(saved.Hash) == 0 {
		return false, errors.New("there's no pairing password")
	}
	if len(password) > longestPassword {
		return false, nil
	}
	hash, err := scrypt.Key([]byte(password), saved.Salt, saved.N, saved.R, saved.P, len(saved.Hash))
	if err != nil {
		return false, fmt.Errorf("hashing a password: %w", err)
	}
	return subtle.ConstantTimeCompare(hash, saved.Hash) == 1, nil
}

// Choose sets the pairing password, without asking for the old one.
func (p *Passwords) Choose(password string) error {
	if !isFit(password) {
		return ErrUnfitPassword
	}
	salt := make([]byte, 16)
	// It never fails, by its documentation.
	_, _ = rand.Read(salt)
	hash, err := scrypt.Key([]byte(password), salt, p.scryptN, scryptR, scryptP, 32)
	if err != nil {
		return fmt.Errorf("hashing the pairing password: %w", err)
	}
	if err := privatefiles.WriteJSON(p.file, savedPassword{N: p.scryptN, R: scryptR, P: scryptP, Salt: salt, Hash: hash}); err != nil {
		return fmt.Errorf("writing the pairing password's hash: %w", err)
	}
	return nil
}

func isFit(password string) bool {
	return utf8.ValidString(password) && utf8.RuneCountInString(password) >= shortestPassword &&
		len(password) <= longestPassword && !strings.ContainsFunc(password, unicode.IsControl)
}
