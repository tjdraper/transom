package connections

import (
	"io"
	"sync"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// outbox holds the messages a client hasn't taken yet, so answering never waits on a slow one.
type outbox struct {
	mu      sync.Mutex
	changed *sync.Cond
	queue   [][]byte
	size    int
	limit   int
	closed  bool
}

func newOutbox(limit int) *outbox {
	o := &outbox{limit: limit}
	o.changed = sync.NewCond(&o.mu)
	return o
}

// allow changes how much can wait.
func (o *outbox) allow(limit int) {
	o.mu.Lock()
	defer o.mu.Unlock()
	o.limit = limit
}

// add queues a message, and reports whether there was room. Once the outbox is closed, messages are
// dropped.
func (o *outbox) add(message []byte) bool {
	o.mu.Lock()
	defer o.mu.Unlock()
	if o.closed {
		return true
	}
	if o.size+len(message) > o.limit {
		return false
	}
	o.push(message)
	return true
}

// close lets what's queued go, then last if there is one, and takes nothing more.
func (o *outbox) close(last []byte) {
	o.mu.Lock()
	defer o.mu.Unlock()
	if o.closed {
		return
	}
	if last != nil {
		o.push(last)
	}
	o.closed = true
	o.changed.Signal()
}

// replace drops everything queued, for a client that isn't taking it, and leaves only last.
func (o *outbox) replace(last []byte) {
	o.mu.Lock()
	defer o.mu.Unlock()
	if o.closed {
		return
	}
	o.queue, o.size = nil, 0
	o.push(last)
	o.closed = true
}

func (o *outbox) push(message []byte) {
	o.queue = append(o.queue, message)
	o.size += len(message)
	o.changed.Signal()
}

// writeTo writes messages as they're queued, until the outbox is closed and empty, or a write fails.
func (o *outbox) writeTo(w io.Writer) error {
	for {
		message, ok := o.next()
		if !ok {
			return nil
		}
		if err := protocol.WriteMessage(w, message); err != nil {
			o.abandon()
			return err //nolint:wrapcheck // The caller only closes the connection.
		}
	}
}

func (o *outbox) next() ([]byte, bool) {
	o.mu.Lock()
	defer o.mu.Unlock()
	for len(o.queue) == 0 {
		if o.closed {
			return nil, false
		}
		o.changed.Wait()
	}
	message := o.queue[0]
	o.queue = o.queue[1:]
	o.size -= len(message)
	return message, true
}

func (o *outbox) abandon() {
	o.mu.Lock()
	defer o.mu.Unlock()
	o.queue, o.size, o.closed = nil, 0, true
}
