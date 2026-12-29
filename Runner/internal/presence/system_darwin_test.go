package presence

import (
	"context"
	"log/slog"
	"testing"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

func TestTheMacTakesOnlyItsOwnProof(t *testing.T) {
	tests := map[string]struct {
		given    protocol.Presence
		confirms bool
		isProof  bool
		isAsked  bool
	}{
		"someone confirms": {protocol.Presence{Kind: System}, true, true, true},
		"nobody does":      {protocol.Presence{Kind: System}, false, false, true},
		"a password":       {protocol.Presence{Kind: AccountPassword, Password: "made-up password"}, true, false, false},
		"no kind":          {protocol.Presence{}, true, false, false},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			// Arrange
			isAsked := false
			screen := New("", slog.New(slog.DiscardHandler))
			screen.ask = func(context.Context) bool { isAsked = true; return test.confirms }

			// Act
			refusal := screen.Prove(t.Context(), test.given)

			// Assert
			if (refusal == nil) != test.isProof || isAsked != test.isAsked {
				t.Errorf("got %v, and asked: %v", refusal, isAsked)
			}
			if refusal != nil && refusal.Code != protocol.CodePresenceFailed {
				t.Errorf("got %v", refusal.Code)
			}
		})
	}
}
