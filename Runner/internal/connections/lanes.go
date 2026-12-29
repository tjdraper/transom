package connections

import "sync"

// lanes keep one client's requests about the same document in the order they were sent, while the ones
// about others go on beside them.
type lanes struct {
	mu   sync.Mutex
	last map[string]chan struct{}
}

// enter takes a place behind every earlier request about any of the names. wait returns once those are
// done, and done lets the next ones go.
func (l *lanes) enter(names []string) (wait, done func()) {
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.last == nil {
		l.last = map[string]chan struct{}{}
	}
	mine := make(chan struct{})
	var before []chan struct{}
	for _, name := range names {
		if earlier := l.last[name]; earlier != nil && earlier != mine {
			before = append(before, earlier)
		}
		l.last[name] = mine
	}
	wait = func() {
		for _, earlier := range before {
			<-earlier
		}
	}
	done = func() {
		l.mu.Lock()
		defer l.mu.Unlock()
		close(mine)
		for _, name := range names {
			if l.last[name] == mine {
				delete(l.last, name)
			}
		}
	}
	return wait, done
}
