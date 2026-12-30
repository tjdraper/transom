package connections

import (
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"math/rand/v2"
	"net"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/client"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/rope"
)

// scene is a file that people and programs write to at once, while everything that can fail does.
type scene struct {
	t       *testing.T
	random  *rand.Rand
	server  runningServer
	path    string
	people  []*person
	words   int
	written []string
	story   []string
	// small is how large a small document is to the runner.
	small int64
	// filler is lines that nobody changes, which make the text a large one.
	filler string
}

// person has the file open on a device of their own.
type person struct {
	scene    *scene
	options  client.Options
	session  *client.Session
	document *client.Document
	conn     net.Conn
	arrived  chan protocol.Envelope
	// asked is how many requests have no answer yet.
	asked int
	// said is what went back and forth, for a story that ends badly.
	said []string
}

func TestNoWordIsEverLost(t *testing.T) {
	noWordIsEverLost(t, stories(t), 0, "")
}

// The same, with the text kept as a large one is.
func TestNoWordIsEverLostFromATextKeptInParts(t *testing.T) {
	noWordIsEverLost(t, stories(t), 1, "")
}

func TestNoWordIsEverLostFromALargeText(t *testing.T) {
	var filler strings.Builder
	for i := range 40_000 {
		// No two the same, or a word could be merged into the middle of them.
		fmt.Fprintf(&filler, "line %d that nobody ever changes, of a very long log\n", i)
	}
	noWordIsEverLost(t, max(1, stories(t)/6), 0, filler.String())
}

func noWordIsEverLost(t *testing.T, stories uint64, small int64, filler string) {
	t.Helper()
	for seed := range stories {
		t.Run(fmt.Sprint(seed), func(t *testing.T) {
			t.Parallel()
			s := &scene{
				t: t, random: rand.New(rand.NewPCG(seed, 7)), //nolint:gosec // G404: only a made-up story comes from it.
				path: filepath.Join(folderOf(t), "notes.txt"), small: small, filler: filler,
			}
			s.server = startKeeping(t, dataFolder(t), small, nil)
			write(t, s.path, "one\ntwo\nthree\n"+filler+"four\nfive\n")
			for i := range 2 {
				made := 0
				p := &person{scene: s, options: client.Options{
					Client: protocol.ClientInfo{Kind: "app", Version: "1.0", Platform: "macOS"}, Interactive: true,
					NewID: func() string { made++; return fmt.Sprintf("e_%d_%d_%d", seed, i, made) },
				}}
				p.session = client.NewSession(p.options, nil)
				p.document = p.session.Open(s.path)
				p.connect()
				s.people = append(s.people, p)
			}
			s.settle()
			for range 120 {
				s.happen()
			}
			for _, p := range s.people {
				p.connect()
			}
			s.settle()
			s.check()
		})
	}
}

func (s *scene) tell(format string, arguments ...any) {
	s.story = append(s.story, fmt.Sprintf(format, arguments...))
}

func (s *scene) word() string {
	s.words++
	word := fmt.Sprintf("<%d>", s.words)
	s.written = append(s.written, word)
	return word
}

func (s *scene) happen() {
	p := s.people[s.random.IntN(len(s.people))]
	switch s.random.IntN(20) {
	case 0, 1, 2, 3, 4, 5, 6:
		p.typeWord()
	case 7, 8:
		s.anotherProgramWrites()
	case 9, 10:
		s.tell("a save")
		p.session.Save(p.document)
	case 11:
		s.tell("a drop")
		p.disconnect()
	case 12:
		p.relaunch()
	case 13:
		s.killRunner()
	case 14:
		p.connect()
	case 15:
		p.settleConflict()
	case 16:
		time.Sleep(time.Duration(s.random.IntN(120)) * time.Millisecond)
	}
	for _, p := range s.people {
		if s.random.IntN(3) > 0 {
			p.exchange()
		}
	}
}

// addWord puts a word at the start or the end of a line, or on a line of its own.
func (s *scene) addWord(text string) protocol.Change {
	word := s.word()
	starts := []int{0}
	filler, fillerEnd := -1, -1
	if s.filler != "" {
		filler = strings.Index(text, s.filler)
		fillerEnd = filler + len(s.filler)
	}
	for i := 0; i < len(text); i++ {
		if i == filler {
			i = fillerEnd - 1
		}
		if text[i] == '\n' {
			starts = append(starts, i+1)
		}
	}
	at := starts[s.random.IntN(len(starts))]
	switch s.random.IntN(3) {
	case 0:
		word += "\n"
	case 1:
		if end := strings.IndexByte(text[at:], '\n'); end >= 0 && (at > filler || at+end < filler) {
			at += end
		}
	}
	return protocol.Change{Start: protocol.ByteOffset(at), End: protocol.ByteOffset(at), Text: word}
}

func (p *person) typeWord() {
	change := p.scene.addWord(p.document.Text())
	if err := p.document.Type([]protocol.Change{change}); err != nil {
		// Its text hasn't arrived, so nothing was typed.
		p.scene.written = p.scene.written[:len(p.scene.written)-1]
		return
	}
	p.scene.tell("%s typed", change.Text)
}

func (s *scene) anotherProgramWrites() {
	before, err := os.ReadFile(s.path)
	must(s.t, err)
	change := s.addWord(string(before))
	// A program that wrote over a save it hadn't seen would lose words all by itself.
	if now, err := os.ReadFile(s.path); err != nil || string(now) != string(before) {
		s.written = s.written[:len(s.written)-1]
		return
	}
	after, err := protocol.Apply(rope.New(string(before)), []protocol.Change{change})
	must(s.t, err)
	s.tell("a program found %q", s.withoutFiller(string(before)))
	if s.random.IntN(2) == 0 {
		s.tell("%s written in place", change.Text)
		must(s.t, os.WriteFile(s.path, []byte(after.String()), 0o600)) //nolint:gosec // G703: the test's own file.
		return
	}
	s.tell("%s written by replacing the file", change.Text)
	must(s.t, os.WriteFile(s.path+".next", []byte(after.String()), 0o600)) //nolint:gosec // G703: the same.
	must(s.t, os.Rename(s.path+".next", s.path))
}

// settleConflict keeps both sides, since no word may go.
func (p *person) settleConflict() {
	conflicts := p.document.State().Conflicts
	if len(conflicts) == 0 || conflicts[0].Other.Text == nil {
		return
	}
	other := *conflicts[0].Other.Text
	if other != "" && !strings.HasSuffix(other, "\n") {
		other += "\n"
	}
	at := conflicts[0].Start
	if p.document.Resolve([]string{conflicts[0].ConflictID}, []protocol.Change{{Start: at, End: at, Text: other}}) == nil {
		p.scene.tell("a conflict settled with %q", other)
	}
}

// dataFolder has a short path, since a socket's can't be long on a Mac.
func dataFolder(t *testing.T) string {
	t.Helper()
	folder, err := os.MkdirTemp("/tmp", "transom")
	must(t, err)
	t.Cleanup(func() { _ = os.RemoveAll(folder) })
	return folder
}

// leaveIn puts what's in the journal and beside it in a folder, which is all that a killed runner leaves.
// Copying takes a moment, so it starts over when the runner wrote something meanwhile.
func (s *scene) leaveIn(folder string) {
	journal := filepath.Join(s.server.folder, "documents.journal")
	for {
		body, err := os.ReadFile(journal) //nolint:gosec // G304: the test's own file.
		must(s.t, err)
		must(s.t, os.WriteFile(filepath.Join(folder, "documents.journal"), body, 0o600)) //nolint:gosec // G703: the same.
		texts := filepath.Join(folder, "texts")
		must(s.t, os.RemoveAll(texts))
		copied := os.CopyFS(texts, os.DirFS(filepath.Join(s.server.folder, "texts")))
		now, err := os.ReadFile(journal) //nolint:gosec // G304: the same.
		must(s.t, err)
		if string(now) == string(body) && (copied == nil || errors.Is(copied, fs.ErrNotExist)) {
			return
		}
	}
}

func (s *scene) killRunner() {
	s.tell("the runner killed")
	folder := dataFolder(s.t)
	s.leaveIn(folder)
	s.server.stop()
	for _, p := range s.people {
		p.disconnect()
	}
	s.server = startKeeping(s.t, folder, s.small, nil)
	for _, p := range s.people {
		p.connect()
	}
}

func (p *person) relaunch() {
	p.scene.tell("an app killed")
	body, err := client.MarshalKept(p.session.Kept())
	must(p.scene.t, err)
	p.disconnect()
	kept, err := client.UnmarshalKept(body)
	must(p.scene.t, err)
	p.session = client.NewSession(p.options, kept)
	p.document = p.session.Open(p.scene.path)
	p.connect()
}

func (p *person) connect() {
	if p.conn != nil {
		return
	}
	conn, err := (&net.Dialer{}).DialContext(p.scene.t.Context(), "unix", p.scene.server.socket)
	must(p.scene.t, err)
	p.scene.t.Cleanup(func() { _ = conn.Close() })
	arrived := make(chan protocol.Envelope, 1000)
	go func() {
		defer close(arrived)
		for {
			body, err := protocol.ReadMessage(conn, protocol.MaxMessageSize)
			if err != nil {
				return
			}
			envelope, err := protocol.DecodeEnvelope(body)
			if err != nil {
				return
			}
			arrived <- envelope
		}
	}()
	p.conn, p.arrived, p.asked = conn, arrived, 0
	p.session.Connected()
}

func (p *person) disconnect() {
	if p.conn == nil {
		return
	}
	_ = p.conn.Close()
	p.conn = nil
	p.session.Disconnected()
}

// exchange sends what's due, and takes what has arrived, and reports whether there was anything.
func (p *person) exchange() (isBusy bool) {
	if p.conn == nil {
		return false
	}
	defer func() { isBusy = isBusy || p.asked > 0 }()
	for {
		message, ok, err := p.session.Next()
		must(p.scene.t, err)
		if !ok {
			break
		}
		isBusy = true
		p.send(message)
	}
	for {
		select {
		case envelope, ok := <-p.arrived:
			if !ok {
				p.disconnect()
				return true
			}
			isBusy = true
			p.heard("<", envelope)
			if envelope.ID != nil {
				p.asked--
			}
			if envelope.IsRefused() && envelope.Error.Code != protocol.CodeVersionGone && envelope.Error.Code != protocol.CodeOutOfDate {
				p.scene.fail("the runner refused with %v", envelope.Error)
			}
			if err := p.session.Receive(envelope); err != nil {
				p.scene.fail("%v", err)
			}
		default:
			return isBusy
		}
	}
}

func (p *person) send(message protocol.Envelope) {
	p.heard(">", message)
	p.asked++
	body, err := json.Marshal(message)
	must(p.scene.t, err)
	if err := protocol.WriteMessage(p.conn, body); err != nil {
		p.disconnect()
	}
}

// settle goes on until nobody has anything to say, and nothing on disk is left to be noticed.
func (s *scene) settle() {
	quietSince := time.Now()
	for giveUp := time.Now().Add(20 * time.Second); time.Since(quietSince) < 700*time.Millisecond; {
		if time.Now().After(giveUp) {
			s.fail("it never settled")
		}
		for _, p := range s.people {
			p.connect()
			if p.exchange() {
				quietSince = time.Now()
			}
		}
		time.Sleep(time.Millisecond)
	}
}

func (s *scene) check() {
	first := s.people[0].document
	for _, p := range s.people {
		if refusal := p.document.Refusal(); refusal != nil && refusal.Code != protocol.CodeOutOfDate {
			s.fail("a document stopped with %v", refusal)
		}
		if p.document.Text() != first.Text() {
			s.fail("one device shows\n%q\nand another\n%q", s.withoutFiller(first.Text()), s.withoutFiller(p.document.Text()))
		}
	}
	if !strings.Contains(first.Text(), s.filler) {
		s.fail("the filler isn't as it was")
	}
	everything := first.Text()
	for _, conflict := range first.State().Conflicts {
		if conflict.Other.Text == nil {
			s.fail("a conflict's other text never arrived")
		}
		everything += "|" + *conflict.Other.Text
	}
	saved, err := os.ReadFile(s.path)
	must(s.t, err)
	for _, word := range s.written {
		if !strings.Contains(everything, word) {
			s.fail("%s is gone from\n%q\nand the file has\n%q", word, s.withoutFiller(everything), s.withoutFiller(string(saved)))
		}
	}
	if state := first.State(); !state.Unsaved && len(state.Conflicts) == 0 && string(saved) != first.Text() {
		s.fail("it says it's saved, with %q, and the file has %q", s.withoutFiller(first.Text()), s.withoutFiller(string(saved)))
	}
}

func (s *scene) withoutFiller(text string) string {
	if s.filler == "" {
		return text
	}
	return strings.ReplaceAll(text, s.filler, "(the filler)\n")
}

func (p *person) heard(way string, message protocol.Envelope) {
	body, err := json.Marshal(message)
	must(p.scene.t, err)
	p.said = append(p.said, fmt.Sprintf("%d %s %s", len(p.scene.story), way, body))
}

func (s *scene) fail(format string, arguments ...any) {
	s.t.Helper()
	for i, p := range s.people {
		s.story = append(s.story, fmt.Sprintf("person %d last heard:", i))
		s.story = append(s.story, p.said[max(0, len(p.said)-40):]...)
	}
	s.t.Fatalf("%s\nafter:\n%s", fmt.Sprintf(format, arguments...), strings.Join(s.story, "\n"))
}

// stories is how many to try. TRANSOM_STORIES asks for more than there's time for on every run.
func stories(t *testing.T) uint64 {
	t.Helper()
	asked := os.Getenv("TRANSOM_STORIES")
	if asked == "" {
		return 24
	}
	count, err := strconv.ParseUint(asked, 10, 64)
	must(t, err)
	return count
}
