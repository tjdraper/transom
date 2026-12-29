package connections

import (
	"context"
	"encoding/json"
	"errors"
	"net"
	"sync"
	"sync/atomic"
	"time"

	"github.com/tjdraper/transom/Runner/internal/documents"
	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// largestID is the highest request ID every client's numbers can hold exactly.
const largestID = 1 << 53

// connection is one client on this computer.
type connection struct {
	server *Server
	conn   *net.UnixConn
	outbox *outbox
	// watching is what this client wants to hear of.
	watching *watchingFor

	// greeted is set by the goroutine that reads, and never unset.
	greeted atomic.Bool

	ctx     context.Context
	cancel  context.CancelFunc
	running sync.WaitGroup

	mu sync.Mutex
	// asked are the requests being answered, by their IDs.
	asked map[int64]context.CancelFunc

	documents *documents.Client
	lanes     lanes
	unsaved   unsavedTold
}

func newConnection(server *Server, conn *net.UnixConn) *connection {
	c := &connection{
		server: server, conn: conn, outbox: newOutbox(server.waitingAtMost), asked: map[int64]context.CancelFunc{},
	}
	c.ctx, c.cancel = context.WithCancel(context.Background())
	c.watching = newWatchingFor(c)
	c.documents = server.Documents.NewClient(server.Runner.Name, c.notify)
	return c
}

// serve reads messages until the client leaves or has to be closed.
func (c *connection) serve() {
	started := time.Now()
	written := make(chan struct{})
	go func() {
		defer close(written)
		if err := c.outbox.writeTo(c.conn); err != nil {
			// Reading ends too, since nothing it asks for can be answered.
			_ = c.conn.Close()
		}
	}()

	for c.takeOne() {
	}

	c.cancel()
	c.running.Wait()
	c.watching.stop()
	c.documents.Leave()
	_ = c.conn.SetWriteDeadline(time.Now().Add(closingTakes))
	c.outbox.close(nil)
	<-written
	_ = c.conn.Close()
	if c.greeted.Load() {
		c.server.Log.Info("a client left", "after", time.Since(started).Round(time.Millisecond))
	}
}

// end closes the connection from the runner's side, once the client has been told why.
func (c *connection) end(reason string) {
	c.outbox.close(closing(reason))
	c.stopReading()
}

func (c *connection) stopReading() {
	_ = c.conn.SetReadDeadline(time.Now())
}

func closing(reason string) []byte {
	// Neither can fail to encode.
	params, _ := json.Marshal(protocol.Closing{Reason: reason})
	body, _ := json.Marshal(protocol.Envelope{JSONRPC: "2.0", Method: "connection/closing", Params: params})
	return body
}

// takeOne reads a message and acts on it, and reports whether to go on.
func (c *connection) takeOne() bool {
	body, err := protocol.ReadMessage(c.conn, protocol.MaxMessageSize)
	if err != nil {
		if errors.Is(err, protocol.ErrEmptyMessage) || errors.Is(err, protocol.ErrMessageTooLarge) {
			c.server.Log.Warn("closed a connection that sent a message of a size that isn't allowed")
		}
		return false
	}
	envelope, err := protocol.DecodeEnvelope(body)
	if err != nil {
		c.server.Log.Warn("closed a connection that sent a malformed message")
		return false
	}
	if !c.greeted.Load() {
		return c.greet(envelope)
	}
	if envelope.ID == nil {
		c.takeNotification(envelope)
		return true
	}
	c.takeRequest(*envelope.ID, envelope)
	return true
}

// greet takes what comes before hello has been answered.
func (c *connection) greet(envelope protocol.Envelope) bool {
	if envelope.ID == nil || (envelope.Method != "hello" && envelope.Method != "health") {
		c.server.Log.Warn("closed a connection that didn't start with hello")
		return false
	}
	params, refusal := readParams(envelope)
	if refusal != nil {
		c.answer(*envelope.ID, nil, refusal)
		return true
	}
	hello, ok := params.(*protocol.Hello)
	if !ok {
		c.answer(*envelope.ID, protocol.Empty{}, nil)
		return true
	}
	if hello.Protocol.Version <= 0 || hello.Protocol.Oldest <= 0 {
		c.answer(*envelope.ID, nil, protocol.InvalidParams())
		return true
	}
	c.answer(*envelope.ID, protocol.HelloResult{
		Protocol: protocol.Current, Features: []string{}, SignedIn: true, Runner: &c.server.Runner,
	}, nil)
	agreement := protocol.Agree(hello.Protocol, protocol.Current)
	if agreement != protocol.Compatible {
		c.server.Log.Warn("closed a client of a version this runner can't work with", "agreement", string(agreement))
		return false
	}
	c.greeted.Store(true)
	c.server.Log.Info("a client connected", "kind", knownKind(hello.Client.Kind))
	return true
}

// knownKind keeps whatever else a client calls itself out of the log.
func knownKind(kind string) string {
	if kind == "app" || kind == "command" {
		return kind
	}
	return "other"
}

func (c *connection) takeNotification(envelope protocol.Envelope) {
	if envelope.Method != "cancel" {
		return
	}
	params, refusal := readParams(envelope)
	if refusal != nil {
		return
	}
	if cancelled, ok := params.(*protocol.Cancel); ok {
		c.mu.Lock()
		defer c.mu.Unlock()
		if stop := c.asked[cancelled.ID]; stop != nil {
			stop()
		}
	}
}

// takeRequest answers a request without holding up the ones after it.
func (c *connection) takeRequest(id int64, envelope protocol.Envelope) {
	if envelope.JSONRPC != "2.0" || envelope.Method == "" || id < 0 || id > largestID {
		c.answer(id, nil, protocol.InvalidRequest())
		return
	}
	handle, ok := c.server.handlers[envelope.Method]
	about, isAboutDocuments := documentHandlers[envelope.Method]
	if !ok && !isAboutDocuments {
		c.answer(id, nil, protocol.MethodNotFound())
		return
	}
	params, refusal := readParams(envelope)
	if refusal != nil {
		c.answer(id, nil, refusal)
		return
	}
	ctx, stop := context.WithCancel(c.ctx)
	if !c.begin(id, stop) {
		stop()
		c.answer(id, nil, protocol.InvalidRequest())
		return
	}
	if isAboutDocuments {
		// It takes its place here, where requests are still in the order they were sent.
		wait, done := c.lanes.enter(about.names(params))
		c.unsaved.begin()
		c.running.Go(func() {
			defer stop()
			defer done()
			wait()
			about.handle(ctx, c, params, func(result any, refusal *protocol.Error) {
				c.finish(id)
				c.answer(id, result, refusal)
			})
			if c.unsaved.end() {
				c.tellUnsaved()
			}
		})
		return
	}
	c.running.Go(func() {
		defer stop()
		result, refusal := handle(ctx, c, params)
		c.finish(id)
		c.answer(id, result, refusal)
	})
}

func (c *connection) begin(id int64, stop context.CancelFunc) bool {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.asked[id] != nil {
		return false
	}
	c.asked[id] = stop
	return true
}

func (c *connection) finish(id int64) {
	c.mu.Lock()
	defer c.mu.Unlock()
	delete(c.asked, id)
}

func (c *connection) answer(id int64, result any, refusal *protocol.Error) {
	envelope := protocol.Envelope{JSONRPC: "2.0", ID: &id, Error: refusal}
	var err error
	if refusal == nil {
		envelope.Result, err = json.Marshal(result)
	}
	var body []byte
	if err == nil {
		body, err = json.Marshal(envelope)
	}
	if err != nil || len(body) > protocol.MaxMessageSize {
		c.server.Log.Error("an answer couldn't be sent", "tooLarge", err == nil)
		// A refusal always encodes.
		body, _ = json.Marshal(protocol.Envelope{JSONRPC: "2.0", ID: &id, Error: protocol.Failed()})
	}
	c.send(body)
}

// notify tells the client something it didn't ask for just now.
func (c *connection) notify(method string, params any) {
	encoded, err := json.Marshal(params)
	var body []byte
	if err == nil {
		body, err = json.Marshal(protocol.Envelope{JSONRPC: "2.0", Method: method, Params: encoded})
	}
	if err != nil || len(body) > protocol.MaxMessageSize {
		c.server.Log.Error("a notification couldn't be sent", "method", method, "tooLarge", err == nil)
		return
	}
	c.send(body)
}

func (c *connection) send(body []byte) {
	if !c.outbox.add(body) {
		c.server.Log.Warn("closed a client that wasn't taking its messages")
		c.outbox.replace(closing("tooSlow"))
		c.stopReading()
	}
}
