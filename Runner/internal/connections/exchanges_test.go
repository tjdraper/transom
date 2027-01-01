package connections

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"reflect"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/protocoltest"
	"github.com/tjdraper/transom/Runner/internal/rope"
)

// playable are the exchanges about documents that a real runner can have with a real folder. The
// others need another slice, or have sizes that are made up.
var playable = map[string]string{
	"06-editing-on-two-devices":                    "caf\u00e9\n\U0001F600\n",
	"07-an-edit-crosses-a-change-in-another-line":  "one\ntwo\nthree\n",
	"08-an-edit-crosses-a-change-in-the-same-line": "one\ntwo\nthree\n",
	"09-typed-and-deleted-as-a-change-arrives":     "one\ntwo\nthree\n",
	"10-back-with-a-waiting-edit":                  "one\ntwo\nthree\n",
	"11-back-with-an-edit-to-the-same-line":        "one\ntwo\nthree\n",
	"12-relaunched-with-an-unanswered-edit":        "one\ntwo\nthree\n",
	"13-renamed-while-away":                        "one\ntwo\nthree\n",
	"14-the-runner-lost-its-data":                  "one\ntwo\nthree\n",
	"15-deleted-while-away":                        "one\ntwo\nthree\n",
	"17-saving":                                    "one\ntwo\nthree\n",
	"18-many-files-at-once":                        "",
	"32-saving-as-another-file":                    "one\ntwo\nthree\n",
	"25-one-file-under-two-paths":                  "one\ntwo\nthree\n",
	"34-a-scratch-file":                            "one\ntwo\nthree\n",
	"36-saving-a-file-that-was-just-deleted":       "one\ntwo\nthree\n",
}

// neverArrive are the steps whose message the runner never gets, since the connection is lost first.
var neverArrive = map[string]string{
	"12-relaunched-with-an-unanswered-edit": "document/edit",
	"14-the-runner-lost-its-data":           "document/upload",
}

// player plays one exchange. The fixture's own values, such as doc_4, stand for the real ones.
type player struct {
	t      *testing.T
	folder string
	server *runningServer
	// serving is what's behind server.
	serving *Server
	names   protocoltest.Names
	// real and fixed map between the fixture's values and the runner's.
	real    map[string]any
	devices map[string]*played
	// lost is the method of the first message that never arrives.
	lost string
	// held are messages sent just as something changes on disk. The runner hears of that first.
	held []func()
	// hasDisk is whether the last change on disk hasn't been heard of yet.
	hasDisk bool
}

type played struct {
	*asking

	name string
}

func TestTheRunnerPlaysItsPartInTheExchanges(t *testing.T) {
	exchanges := protocoltest.Exchanges(t)
	for name, text := range playable {
		exchange, ok := exchanges[name]
		if !ok {
			t.Errorf("there's no exchange %s", name)
			continue
		}
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			play(t, exchange, text, neverArrive[name])
		})
	}
}

func play(t *testing.T, exchange protocoltest.Exchange, text, lost string) {
	folder := folderOf(t)
	if text != "" {
		write(t, filepath.Join(folder, "notes.txt"), text)
	}
	write(t, filepath.Join(folder, "a.php"), "total\n")
	write(t, filepath.Join(folder, "b.php"), "$ total\n")
	write(t, filepath.Join(folder, "logo.png"), "\x89PNG\x00")
	write(t, filepath.Join(folder, "secret.txt"), "secret")
	must(t, os.Chmod(filepath.Join(folder, "secret.txt"), 0))
	must(t, os.Symlink(folder, filepath.Join(folder, "latest")))
	p := &player{t: t, folder: folder, names: protocoltest.Names{}, real: map[string]any{}, devices: map[string]*played{}, lost: lost}
	p.start(exchange)
	if name := "b.php"; text == "" {
		read := asked[protocol.ReadFileResult](p.any(), "files/read", protocol.ReadFile{Path: filepath.Join(folder, name), Length: 1})
		p.real["revision r_5"] = read.Revision
	}
	for i, step := range exchange.Steps {
		isCrossed := i+1 < len(exchange.Steps) && exchange.Steps[i+1].Disk != nil
		p.step(i, step, isCrossed)
		if t.Failed() {
			return
		}
	}
}

func (p *player) any() *asking {
	for _, device := range p.devices {
		return device.asking
	}
	p.t.Fatal("nobody is connected")
	return nil
}

func (p *player) start(exchange protocoltest.Exchange) {
	p.startServer()
	for name := range exchange.Connections {
		p.connect(name)
	}
	added := asked[protocol.AddProjectResult](p.any(), "projects/add", protocol.Path{Path: p.folder})
	p.real["projectId p_1"] = added.Project.ProjectID
}

func (p *player) startServer() {
	server := start(p.t, func(s *Server) { p.serving = s })
	p.server = &server
}

// disconnect waits for the runner to notice, as it would have by the time someone's back.
func (p *player) disconnect(device *played) {
	p.t.Helper()
	count := func() int {
		p.serving.mu.Lock()
		defer p.serving.mu.Unlock()
		return len(p.serving.open)
	}
	before := count()
	must(p.t, device.conn.Close())
	for giveUp := time.Now().Add(10 * time.Second); count() >= before; time.Sleep(time.Millisecond) {
		if time.Now().After(giveUp) {
			p.t.Fatal("the runner didn't notice that a client left")
		}
	}
}

func (p *player) connect(name string) {
	p.devices[name] = &played{asking: p.server.asking(p.t), name: name}
}

func (p *player) step(i int, step protocoltest.Step, isCrossed bool) {
	p.t.Helper()
	device := p.devices[step.On]
	switch {
	case step.Disk != nil:
		p.disk(step.Disk)
	case step.LosesData:
		p.startServer()
	case step.Drops, step.Relaunches:
		p.disconnect(device)
	case step.Connects:
		p.connect(step.On)
	case step.Client != nil:
		message := string(p.toReal(p.names.Fill(p.t, step.Client)))
		switch {
		case strings.Contains(message, `"hello"`), strings.Contains(message, `"auth/signIn"`):
		case p.lost != "" && strings.Contains(message, `"`+p.lost+`"`):
			// Another with the same method, later, does arrive.
			p.lost = ""
		case isCrossed:
			p.held = append(p.held, func() { device.send(message) })
		default:
			device.send(message)
		}
	case step.Runner != nil:
		p.expect(i, device, step.Runner)
	}
}

func (p *player) disk(step json.RawMessage) {
	p.t.Helper()
	var change struct {
		Path, Text, RenamedTo string
		Deleted               bool
	}
	must(p.t, json.Unmarshal(step, &change))
	path := p.realPath(change.Path)
	p.hasDisk = true
	switch {
	case change.Deleted:
		must(p.t, os.Remove(path))
	case change.RenamedTo != "":
		must(p.t, os.Rename(path, p.realPath(change.RenamedTo)))
	default:
		must(p.t, os.WriteFile(path, []byte(change.Text), 0o600))
	}
}

func (p *player) realPath(path string) string {
	if path == "/root/secret.txt" {
		return filepath.Join(p.folder, "secret.txt")
	}
	return strings.Replace(path, "/home/sam/shop", p.folder, 1)
}

// toReal puts the runner's own values in place of the fixture's.
func (p *player) toReal(message json.RawMessage) json.RawMessage {
	var walk func(key string, value any) any
	walk = func(key string, value any) any {
		switch value := value.(type) {
		case map[string]any:
			for key, inner := range value {
				value[key] = walk(key, inner)
			}
			value["jsonrpc"] = "2.0"
			return value
		case []any:
			for i, inner := range value {
				value[i] = walk(strings.TrimSuffix(key, "s"), inner)
			}
			return value
		case string:
			if known, ok := p.real[key+" "+value]; ok {
				return known
			}
			if key == "path" {
				return p.realPath(value)
			}
		}
		return value
	}
	body, err := json.Marshal(walk("", protocoltest.Value(p.t, message)))
	must(p.t, err)
	return body
}

// expect waits for a message like the fixture's.
func (p *player) expect(i int, device *played, message json.RawMessage) {
	p.t.Helper()
	want := protocoltest.Value(p.t, message).(map[string]any)
	if result, ok := want["result"].(map[string]any); ok && (result["protocol"] != nil || (len(result) == 1 && result["runner"] != nil)) {
		return
	}
	if want["id"] != nil {
		for _, send := range p.held {
			send()
		}
		p.held = nil
	}
	p.changeUnshown(want)
	envelope := device.receive()
	body, err := json.Marshal(envelope)
	must(p.t, err)
	got := protocoltest.Value(p.t, body).(map[string]any)
	delete(got, "jsonrpc")
	// The unsaved list of files in no project, or in one that's not open, isn't what a fixture is about.
	if got["method"] == "projects/changed" || (got["method"] == "documents/unsaved" && want["method"] != "documents/unsaved") {
		p.expect(i, device, message)
		return
	}
	if difference := p.difference("", want, got); difference != "" {
		p.t.Fatalf("step %d, to %s: %s\ngot\n%s\nwant\n%s", i, device.name, difference, body, message)
	}
}

// changeUnshown makes a change on disk that an exchange only shows the runner telling of.
func (p *player) changeUnshown(want map[string]any) {
	params, _ := want["params"].(map[string]any)
	by, _ := params["by"].(map[string]any)
	if by["kind"] != "file" || p.hasDisk {
		return
	}
	p.hasDisk = true
	body, err := json.Marshal(params)
	must(p.t, err)
	var changed protocol.DocumentChanged
	must(p.t, json.Unmarshal(body, &changed))
	path := p.realPath(changed.State.Path)
	text, err := os.ReadFile(path) //nolint:gosec // G304: the test's own file.
	must(p.t, err)
	next, err := protocol.Apply(rope.New(string(text)), changed.Changes)
	must(p.t, err)
	must(p.t, os.WriteFile(path, []byte(next.String()), 0o600)) //nolint:gosec // G703: the same.
}

// plainly writes a change one way, of the two that are right when it ends with a newline.
func plainly(change map[string]any) map[string]any {
	text, isText := change["text"].(string)
	end, isNumber := change["end"].(json.Number)
	if !isText || !isNumber || change["start"] == nil || !strings.HasSuffix(text, "\n") || change["start"] == change["end"] {
		return change
	}
	at, _ := end.Int64()
	return map[string]any{"start": change["start"], "end": json.Number(strconv.FormatInt(at-1, 10)), "text": strings.TrimSuffix(text, "\n")}
}

func (p *player) difference(key string, want, got any) string {
	switch key {
	case "openedAt", "changedAt", "message":
		return ""
	case "documentId", "conflictId":
		name := fmt.Sprintf("%s %v", key, want)
		if known, ok := p.real[name]; ok && !reflect.DeepEqual(known, got) {
			return fmt.Sprintf("%s was %v before, and is %v", name, known, got)
		}
		p.real[name] = got
		return ""
	}
	switch want := want.(type) {
	case map[string]any:
		got, ok := got.(map[string]any)
		if !ok || len(got) != len(want) {
			return fmt.Sprintf("%s has other fields", key)
		}
		want, got = plainly(want), plainly(got)
		if want["kind"] == "device" {
			// The real one has every device on its own socket, so they all have its name.
			return ""
		}
		for key, inner := range want {
			if difference := p.difference(key, inner, got[key]); difference != "" {
				return difference
			}
		}
		return ""
	case []any:
		got, ok := got.([]any)
		if !ok || len(got) != len(want) {
			return fmt.Sprintf("%s has another length", key)
		}
		for i := range want {
			if difference := p.difference(strings.TrimSuffix(key, "s"), want[i], got[i]); difference != "" {
				return difference
			}
		}
		return ""
	case string:
		if known, ok := p.real[key+" "+want]; ok {
			want = fmt.Sprint(known)
		}
		if key == "path" && strings.Contains(want, "/Scratch/") && filepath.Base(want) == filepath.Base(fmt.Sprint(got)) {
			// The runner chose it.
			p.real[key+" "+want] = got
			return ""
		}
		if (key == "path" && got == p.realPath(want)) || (key == "name" && got == filepath.Base(p.folder)) || got == want {
			return ""
		}
	default:
		if reflect.DeepEqual(want, got) {
			return ""
		}
	}
	return fmt.Sprintf("%s is %v, not %v", key, got, want)
}
