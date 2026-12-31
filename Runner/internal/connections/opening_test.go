package connections

import (
	"log/slog"
	"strings"
	"testing"
	"time"

	"github.com/tjdraper/transom/Runner/internal/opening"
	"github.com/tjdraper/transom/Runner/internal/protocol"
)

var commitMessage = protocol.OpenRequest{Path: "/home/sam/shop/.git/COMMIT_EDITMSG", UntilClosed: true}

// runs is the transom command, which isn't asked to show anything itself.
func (r runningServer) runs(t *testing.T) *asking {
	t.Helper()
	return r.says(t, `"kind":"app"`, `"kind":"command"`)
}

func (r runningServer) says(t *testing.T, replacing, with string) *asking {
	t.Helper()
	client := &asking{testClient: r.connect(t), next: 1}
	client.send(strings.Replace(hello, replacing, with, 1))
	client.receive()
	return client
}

func (a *asking) hearsRequest() protocol.OpenRequested {
	a.t.Helper()
	return hear(a, "open/requested", func(protocol.OpenRequested) bool { return true })
}

// requests sends a request without waiting for its answer.
func (a *asking) requests(params protocol.OpenRequest) <-chan *protocol.Error {
	came := make(chan *protocol.Error, 1)
	go func() {
		_, refusal := ask[protocol.OpenRequestResult](a, "open/request", params)
		came <- refusal
	}()
	return came
}

func TestAnAppShowsWhatTheCommandAsksFor(t *testing.T) {
	// Arrange
	server := start(t, nil)
	mac, other, command := server.asking(t), server.asking(t), server.runs(t)
	came := command.requests(protocol.OpenRequest{Path: "/home/sam/a.php", Line: 42, Column: 7})

	// Act
	request := mac.hearsRequest()
	asked[protocol.Empty](mac, "open/take", protocol.OpenRequestID{RequestID: request.RequestID})
	_, late := ask[protocol.Empty](other, "open/take", protocol.OpenRequestID{RequestID: request.RequestID})

	// Assert
	want := protocol.OpenRequested{RequestID: request.RequestID, Path: "/home/sam/a.php", Line: 42, Column: 7}
	if request != want || other.hearsRequest() != want {
		t.Errorf("asked for %+v", request)
	}
	refused(t, late, protocol.CodeAlreadyAnswered)
	if refusal := <-came; refusal != nil {
		t.Errorf("the command was refused: %v", refusal)
	}
}

func TestACommandWithNoAppIsToldSoOrWaitsForOne(t *testing.T) {
	// Arrange
	server := start(t, nil)
	command := server.runs(t)
	copying := server.says(t, `"interactive":true`, `"interactive":false`)

	// Act
	_, refusal := ask[protocol.OpenRequestResult](command, "open/request", protocol.OpenRequest{Path: "/home/sam/a.php"})
	came := command.requests(protocol.OpenRequest{Path: "/home/sam/a.php", WaitForApp: true})
	mac := server.asking(t)
	asked[protocol.Empty](mac, "open/take", protocol.OpenRequestID{RequestID: mac.hearsRequest().RequestID})

	// Assert
	refused(t, refusal, protocol.CodeNoApp)
	if late := <-came; late != nil {
		t.Errorf("the command was refused: %v", late)
	}
	copying.hearsNothing("open/requested")
}

func TestAFileThatNoAppTakesIsGivenUpOn(t *testing.T) {
	// Arrange
	server := start(t, func(s *Server) { s.Opening = opening.NewDesk(slog.New(slog.DiscardHandler), 20*time.Millisecond) })
	mac, command := server.asking(t), server.runs(t)

	// Act
	_, refusal := ask[protocol.OpenRequestResult](command, "open/request", protocol.OpenRequest{Path: "/home/sam/a.php"})
	_, late := ask[protocol.Empty](mac, "open/take", protocol.OpenRequestID{RequestID: mac.hearsRequest().RequestID})

	// Assert
	refused(t, refusal, protocol.CodeNoApp)
	refused(t, late, protocol.CodeNotFound)
}

func TestTheCommandHearsThatAFileWasClosed(t *testing.T) {
	// Arrange
	server := start(t, nil)
	mac, other, command := server.asking(t), server.asking(t), server.runs(t)
	came := command.requests(commitMessage)
	id := protocol.OpenRequestID{RequestID: mac.hearsRequest().RequestID}
	asked[protocol.Empty](mac, "open/take", id)
	if refusal := <-came; refusal != nil {
		t.Fatal(refusal)
	}

	// Act
	_, notItsOwn := ask[protocol.Empty](other, "open/close", id)
	command.hearsNothing("open/closed")
	asked[protocol.Empty](mac, "open/close", id)
	closed := hear(command, "open/closed", func(protocol.OpenClosed) bool { return true })
	_, again := ask[protocol.Empty](mac, "open/close", id)

	// Assert
	refused(t, notItsOwn, protocol.CodeNotFound)
	refused(t, again, protocol.CodeNotFound)
	if closed.RequestID != id.RequestID || closed.Lost {
		t.Errorf("heard %+v", closed)
	}
}

func TestTheCommandHearsThatTheAppWentAway(t *testing.T) {
	// Arrange
	server := start(t, nil)
	mac, command := server.asking(t), server.runs(t)
	came := command.requests(commitMessage)
	asked[protocol.Empty](mac, "open/take", protocol.OpenRequestID{RequestID: mac.hearsRequest().RequestID})
	if refusal := <-came; refusal != nil {
		t.Fatal(refusal)
	}

	// Act
	must(t, mac.conn.Close())

	// Assert
	if closed := hear(command, "open/closed", func(protocol.OpenClosed) bool { return true }); !closed.Lost {
		t.Errorf("heard %+v", closed)
	}
}

func TestAFileIsForgottenOnceTheCommandStops(t *testing.T) {
	// Arrange
	server := start(t, nil)
	mac, command := server.asking(t), server.runs(t)
	came := command.requests(commitMessage)
	id := protocol.OpenRequestID{RequestID: mac.hearsRequest().RequestID}
	asked[protocol.Empty](mac, "open/take", id)
	if refusal := <-came; refusal != nil {
		t.Fatal(refusal)
	}

	// Act
	must(t, command.conn.Close())
	time.Sleep(2 * soon)
	_, refusal := ask[protocol.Empty](mac, "open/close", id)

	// Assert
	refused(t, refusal, protocol.CodeNotFound)
}

func TestOnlyAWholePathIsOpened(t *testing.T) {
	server := start(t, nil)
	server.asking(t)
	command := server.runs(t)
	for name, request := range map[string]protocol.OpenRequest{
		"a relative path":     {Path: "a.php"},
		"no path":             {},
		"a path with a zero":  {Path: "/a\x00.php"},
		"a line before 1":     {Path: "/a.php", Line: -1},
		"a column before one": {Path: "/a.php", Line: 1, Column: -1},
	} {
		_, refusal := ask[protocol.OpenRequestResult](command, "open/request", request)
		if refusal == nil || refusal.Code != protocol.CodeInvalidParams {
			t.Errorf("%s got %v", name, refusal)
		}
	}
}

func TestAPairedDeviceCannotOpenFilesInTheApp(t *testing.T) {
	// Arrange
	server := start(t, nil)
	mac := server.asking(t)
	address := server.listens(t)
	device := server.pairs(t, address).signsIn(t, address)

	// Act
	_, request := ask[protocol.OpenRequestResult](device, "open/request", protocol.OpenRequest{Path: "/home/sam/a.php"})
	_, take := ask[protocol.Empty](device, "open/take", protocol.OpenRequestID{RequestID: "o_1"})
	_, closing := ask[protocol.Empty](device, "open/close", protocol.OpenRequestID{RequestID: "o_1"})

	// Assert
	for _, refusal := range []*protocol.Error{request, take, closing} {
		refused(t, refusal, protocol.CodeLocalOnly)
	}
	mac.hearsNothing("open/requested")
}
