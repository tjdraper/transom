package client

import (
	"math/rand/v2"
	"strings"
	"testing"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/rope"
)

var letters = []string{"a", "é", "😀", "\n", ""}

func randomText(random *rand.Rand, length int) string {
	var text strings.Builder
	for range length {
		text.WriteString(letters[random.IntN(len(letters))])
	}
	return text.String()
}

func randomChanges(random *rand.Rand, text string) []protocol.Change {
	boundaries := []protocol.ByteOffset{}
	for i := range text {
		boundaries = append(boundaries, protocol.ByteOffset(i))
	}
	boundaries = append(boundaries, protocol.ByteOffset(len(text)))
	var changes []protocol.Change
	for at := random.IntN(len(boundaries)); at < len(boundaries); at += random.IntN(4) {
		end := min(at+random.IntN(3), len(boundaries)-1)
		changes = append(changes, protocol.Change{
			Start: boundaries[at], End: boundaries[end], Text: randomText(random, random.IntN(4)),
		})
		if at = end; random.IntN(2) == 0 {
			break
		}
	}
	return changes
}

func applied(text string, changes []protocol.Change) string {
	return mustApply(rope.New(text), changes).String()
}

func TestComposingAndSplittingKeepTheText(t *testing.T) {
	random := rand.New(rand.NewPCG(1, 2)) //nolint:gosec // G404: the same texts every time, not a secret.
	for range 50_000 {
		text := randomText(random, 12)
		first := randomChanges(random, text)
		middle := applied(text, first)
		next := randomChanges(random, middle)
		want := applied(middle, next)

		composed := protocol.Compose(first, next)
		if got := applied(text, composed); got != want {
			t.Fatalf("%q with %v then %v joined into %v, which gives %q, not %q", text, first, next, composed, got, want)
		}

		got, rest := text, composed
		for len(rest) > 0 {
			var cut []protocol.Change
			cut, rest = splitChanges(rest, changeWeight+byteWeight*(4+random.IntN(8)))
			got = applied(got, cut)
		}
		if got != want {
			t.Fatalf("%q with %v split, which gives %q, not %q", text, composed, got, want)
		}
	}
}

func TestKeptEditsThatDontFitAreRefused(t *testing.T) {
	kept := []KeptDocument{{Shared: Shared{Text: rope.New("ab")}, Typed: []protocol.Change{{Start: 5, End: 6}}}}
	body, err := MarshalKept(kept)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := UnmarshalKept(body); err == nil {
		t.Error("a damaged file was read")
	}
}

func TestUploadingInPieces(t *testing.T) {
	// The last letter of the first piece would be cut in half.
	text := strings.Repeat("a", pieceSize-1) + "é" + strings.Repeat("b", 10)
	document := restoredDocument(KeptDocument{Shared: Shared{DocumentID: "doc_1", Version: 1, Text: rope.New(text)}}, nil)
	document.step = stepUpload
	document.upload = &upload{documentID: "doc_2"}

	_, params, answer := document.next(true)
	first := params.(protocol.UploadDocument)
	if err := answer(protocol.Envelope{Result: []byte(`{"uploadId":"u_1"}`)}); err != nil {
		t.Fatal(err)
	}
	_, params, _ = document.next(true)
	last := params.(protocol.UploadDocument)

	if len(first.Text) != pieceSize-1 || first.Done || first.Text+last.Text != text {
		t.Errorf("the pieces are %d and %d bytes", len(first.Text), len(last.Text))
	}
	if !last.Done || last.UploadID != "u_1" {
		t.Errorf("the last piece has done %t and the upload %q", last.Done, last.UploadID)
	}
}

// A session with a document the runner refused to open, and one it opened.
func sessionWithRefusedDocument(t *testing.T) (session *Session, refused, good *Document) {
	t.Helper()
	session = NewSession(Options{NewID: func() string { return "e_1" }}, nil)
	session.phase = ready
	refused, good = session.Open("/refused"), session.Open("/good")
	answers := []string{
		`{"id":1,"error":{"code":1020,"message":"no"}}`,
		`{"id":2,"result":{"documentId":"doc_1","version":1,"size":1,"lines":1,"text":"a",` +
			`"state":{"path":"/good","file":"present","writable":true,"encoding":"utf-8","unsaved":false,"conflicts":[]}}}`,
	}
	for _, body := range answers {
		nextMethod(t, session)
		envelope, err := protocol.DecodeEnvelope([]byte(body))
		if err != nil {
			t.Fatal(err)
		}
		if err := session.Receive(envelope); err != nil {
			t.Fatal(err)
		}
	}
	return session, refused, good
}

func nextMethod(t *testing.T, session *Session) string {
	t.Helper()
	message, _, err := session.Next()
	if err != nil {
		t.Fatal(err)
	}
	return message.Method
}

func TestARefusedDocumentBlocksNoSave(t *testing.T) {
	session, refused, good := sessionWithRefusedDocument(t)

	session.Save(refused, good)

	if got := nextMethod(t, session); got != "documents/save" {
		t.Errorf("sent %q, not a save of the good one", got)
	}
}

func TestARefusedDocumentCanBeClosed(t *testing.T) {
	session, refused, _ := sessionWithRefusedDocument(t)

	refused.Close()

	if got := nextMethod(t, session); got != "" || len(session.documents) != 1 {
		t.Errorf("sent %q, and the session holds %d documents", got, len(session.documents))
	}
}

func TestARefusedDocumentIsTriedAgain(t *testing.T) {
	session, refused, _ := sessionWithRefusedDocument(t)

	again := session.Open("/refused")

	if got := nextMethod(t, session); got != "document/open" || again != refused || again.Refusal() != nil {
		t.Errorf("sent %q, with the refusal %v", got, again.Refusal())
	}
}

func TestAClosedDocumentStaysClosedWhenTheConnectionDrops(t *testing.T) {
	session, refused, good := sessionWithRefusedDocument(t)
	refused.Close()
	good.Close()
	if got := nextMethod(t, session); got != "document/close" {
		t.Fatalf("sent %q, not the close", got)
	}

	session.Disconnected()

	if len(session.documents) != 0 {
		t.Errorf("the session still holds %d documents", len(session.documents))
	}
}

func TestAnAnswerWithNoVersionIsRefused(t *testing.T) {
	document := restoredDocument(KeptDocument{
		Shared: Shared{DocumentID: "doc_1", Version: 1, Text: rope.New("a")}, Typed: []protocol.Change{{Start: 1, End: 1, Text: "b"}},
	}, func() string { return "e_1" })
	document.step = stepFollow
	_, _, answer := document.next(true)

	err := answer(protocol.Envelope{Result: []byte(`{}`)})

	if err == nil || document.Text() != "ab" || !document.hasUnanswered() {
		t.Errorf("got %v, with the text %q", err, document.Text())
	}
}

func TestAFileIsntClosedWhileAnotherIsOpening(t *testing.T) {
	session, _, good := sessionWithRefusedDocument(t)
	session.Open("/link")
	if got := nextMethod(t, session); got != "document/open" {
		t.Fatalf("sent %q, not the open", got)
	}

	good.Close()

	if got := nextMethod(t, session); got != "" {
		t.Errorf("sent %q before the other file had opened", got)
	}
}
