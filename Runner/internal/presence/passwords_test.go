package presence

import (
	"bytes"
	"context"
	"log/slog"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

const (
	accounts = "the account's own"
	pairings = "a pairing password"
)

type madeUpAccount struct {
	known Known
}

func (a *madeUpAccount) Password(context.Context) Known { return a.known }

func (a *madeUpAccount) Check(_ context.Context, password string) (bool, error) {
	return password == accounts, nil
}

func passwordsFor(t *testing.T, known Known, chosen string) (*Passwords, *madeUpAccount) {
	t.Helper()
	account := &madeUpAccount{known: known}
	passwords := NewPasswords(t.TempDir(), account, slog.New(slog.DiscardHandler))
	passwords.scryptN = 1 << 10
	if chosen != "" {
		if err := passwords.Choose(chosen); err != nil {
			t.Fatal(err)
		}
	}
	return passwords, account
}

func TestOnlyTheRightKindOfPasswordIsProof(t *testing.T) {
	account := func(password string) protocol.Presence {
		return protocol.Presence{Kind: AccountPassword, Password: password}
	}
	pairing := func(password string) protocol.Presence {
		return protocol.Presence{Kind: PairingPassword, Password: password}
	}
	tests := map[string]struct {
		known   Known
		chosen  string
		given   protocol.Presence
		isProof bool
	}{
		"the account's password":                       {HasPassword, "", account(accounts), true},
		"a wrong account password":                     {HasPassword, "", account("wrong"), false},
		"an empty account password":                    {HasPassword, "", account(""), false},
		"a pairing password where the account has one": {HasPassword, pairings, pairing(pairings), false},
		"the pairing password":                         {HasNone, pairings, pairing(pairings), true},
		"a wrong pairing password":                     {HasNone, pairings, pairing("wrong"), false},
		"an empty pairing password":                    {HasNone, pairings, pairing(""), false},
		"with no pairing password chosen":              {HasNone, "", pairing(""), false},
		"an account's password where it has none":      {HasNone, pairings, account(accounts), false},
		"the kind for a Mac":                           {HasPassword, "", protocol.Presence{Kind: System}, false},
		"no kind":                                      {HasPassword, "", protocol.Presence{Password: accounts}, false},
		"an account nothing is known of":               {Unknown, "", account(accounts), true},
		"the same, with a pairing password":            {Unknown, pairings, pairing(pairings), true},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			// Arrange
			passwords, _ := passwordsFor(t, test.known, test.chosen)

			// Act
			refusal := passwords.Prove(t.Context(), test.given)

			// Assert
			if (refusal == nil) != test.isProof {
				t.Errorf("got %v", refusal)
			}
			code := protocol.CodePresenceFailed
			if test.known == HasNone && test.chosen == "" {
				code = protocol.CodeNotFound
			}
			if refusal != nil && refusal.Code != code {
				t.Errorf("got %v", refusal.Code)
			}
		})
	}
}

func TestAnAccountGivenAPasswordLaterUsesIt(t *testing.T) {
	// Arrange
	passwords, account := passwordsFor(t, HasNone, pairings)
	before := passwords.Kind(t.Context())

	// Act
	account.known = HasPassword

	// Assert
	if after := passwords.Kind(t.Context()); before != PairingPassword || after != AccountPassword {
		t.Errorf("got %s, then %s", before, after)
	}
}

func TestTooManyWrongPasswordsStopTheRightOneToo(t *testing.T) {
	// Arrange
	passwords, _ := passwordsFor(t, HasNone, pairings)
	now := time.Now()
	passwords.limiter.Now = func() time.Time { return now }
	wrong := protocol.Presence{Kind: PairingPassword, Password: "wrong"}
	right := protocol.Presence{Kind: PairingPassword, Password: pairings}
	cancelled, cancel := context.WithCancel(t.Context())
	cancel()

	// Act
	var codes []protocol.Code
	for range 3 {
		codes = append(codes, passwords.Prove(t.Context(), wrong).Code)
	}
	for range 2 {
		codes = append(codes, passwords.Change(t.Context(), "wrong", "another made-up one").Code)
	}
	limited := passwords.Prove(t.Context(), right)
	changing := passwords.Change(t.Context(), pairings, "another made-up one")
	now = now.Add(15 * time.Minute)
	after := passwords.Prove(t.Context(), right)

	// Assert
	if slices.ContainsFunc(codes, func(code protocol.Code) bool { return code != protocol.CodePresenceFailed }) {
		t.Errorf("wrong ones got %v", codes)
	}
	for _, refusal := range []*protocol.Error{limited, changing} {
		if refusal == nil || refusal.Code != protocol.CodeRateLimited || string(refusal.Data) != `{"retryAfter":900}` {
			t.Errorf("past the limit, got %v", refusal)
		}
	}
	if after != nil {
		t.Errorf("once the limit is over, got %v", after)
	}
	// Go chooses either case when both are ready, so a cancelled guess may be made, and then counts.
	if refusal := passwords.Prove(cancelled, wrong); refusal == nil {
		t.Error("a cancelled wrong guess was proof")
	}
}

func TestThePairingPasswordChangesOnlyWithTheOldOne(t *testing.T) {
	// Arrange
	passwords, _ := passwordsFor(t, HasNone, pairings)
	unset, _ := passwordsFor(t, HasPassword, "")
	next := "another made-up one"

	// Act
	wrong := passwords.Change(t.Context(), "wrong", next)
	short := passwords.Change(t.Context(), pairings, "short")
	still := passwords.Prove(t.Context(), protocol.Presence{Kind: PairingPassword, Password: pairings})
	changed := passwords.Change(t.Context(), pairings, next)
	old := passwords.Prove(t.Context(), protocol.Presence{Kind: PairingPassword, Password: pairings})
	proof := passwords.Prove(t.Context(), protocol.Presence{Kind: PairingPassword, Password: next})
	none := unset.Change(t.Context(), "", next)

	// Assert
	if wrong == nil || short == nil || still != nil {
		t.Errorf("a wrong old one got %v, a short new one %v, and then the old one %v", wrong, short, still)
	}
	if changed != nil || old == nil || proof != nil {
		t.Errorf("changing it got %v, then the old one %v, and the new one %v", changed, old, proof)
	}
	if none == nil || unset.HasChosen() {
		t.Errorf("with none to change, got %v", none)
	}
}

func TestOnlyAHashOfThePairingPasswordIsKept(t *testing.T) {
	// Arrange
	var log bytes.Buffer
	folder := t.TempDir()
	passwords := NewPasswords(folder, &madeUpAccount{known: HasNone}, slog.New(slog.NewTextHandler(&log, nil)))

	// Act
	if err := passwords.Choose(pairings); err != nil {
		t.Fatal(err)
	}
	refusal := passwords.Prove(t.Context(), protocol.Presence{Kind: PairingPassword, Password: "a made-up guess"})

	// Assert
	path := filepath.Join(folder, "pairing-password.json")
	text, err := os.ReadFile(path) //nolint:gosec // G304: the test's own file.
	if err != nil || strings.Contains(string(text), pairings) {
		t.Errorf("the file holds %s, %v", text, err)
	}
	if info, err := os.Stat(path); err != nil || info.Mode().Perm() != 0o600 {
		t.Errorf("its mode is %v, %v", info.Mode().Perm(), err)
	}
	if refusal == nil || strings.Contains(log.String(), "a made-up guess") {
		t.Errorf("the log holds the password: %s", log.String())
	}
}

type madeUpTerminal struct {
	isInteractive bool
	types         []string
	said          strings.Builder
}

func (m *madeUpTerminal) IsInteractive() bool { return m.isInteractive }

func (m *madeUpTerminal) ReadPassword(context.Context, string) (string, error) {
	if len(m.types) == 0 {
		return "", os.ErrClosed
	}
	typed := m.types[0]
	m.types = m.types[1:]
	return typed, nil
}

func (m *madeUpTerminal) Say(text string) { m.said.WriteString(text) }

func TestInstallingAsksForAPairingPasswordOnlyWhereOneIsNeeded(t *testing.T) {
	tests := map[string]struct {
		known    Known
		chosen   string
		types    []string
		isScript bool
		// proves is the pairing password that then works.
		proves string
		fails  bool
		isTold bool
	}{
		"an account with a password": {known: HasPassword},
		"one without":                {known: HasNone, types: []string{pairings, pairings}, proves: pairings, isTold: true},
		"one that has chosen before": {known: HasNone, chosen: pairings, proves: pairings},
		"too short, then different, then right": {
			known: HasNone, types: []string{"short", pairings, "other", pairings, pairings}, proves: pairings, isTold: true,
		},
		"never right":                    {known: HasNone, types: []string{"a", "b", "c"}, fails: true, isTold: true},
		"with no terminal":               {known: HasNone, isScript: true, isTold: true},
		"unknown, with a password":       {known: Unknown, types: []string{accounts}},
		"unknown, with a wrong password": {known: Unknown, types: []string{"wrong"}, fails: true},
		"unknown, and it turns out to have none": {
			known: Unknown, types: []string{"", pairings, pairings}, proves: pairings, isTold: true,
		},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			// Arrange
			passwords, _ := passwordsFor(t, test.known, test.chosen)
			terminal := &madeUpTerminal{isInteractive: !test.isScript, types: test.types}

			// Act
			err := passwords.SetUp(t.Context(), terminal)

			// Assert
			if (err != nil) != test.fails || len(terminal.types) != 0 || (terminal.said.Len() > 0) != test.isTold {
				t.Errorf("got %v, with %d left to type, and said %q", err, len(terminal.types), terminal.said.String())
			}
			if passwords.HasChosen() != (test.proves != "") {
				t.Errorf("a pairing password is kept: %v", passwords.HasChosen())
			}
			if test.proves != "" {
				if isRight, err := passwords.isChosen(test.proves); !isRight || err != nil {
					t.Errorf("it doesn't work: %v", err)
				}
			}
		})
	}
}
