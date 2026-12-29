package walking

import (
	"context"
	"runtime"
	"sync"
)

// Spread does work on every processor. Each piece can give more to do, which is done before what's
// waiting already, the last first. It returns once all is done, or as soon as ctx is cancelled, when a
// piece that has started can still be running.
func Spread[Piece any](ctx context.Context, first []Piece, work func(Piece) []Piece) {
	s := &spread[Piece]{waiting: first}
	s.changed = sync.NewCond(&s.mu)
	defer context.AfterFunc(ctx, s.stop)()
	done := make(chan struct{})
	var workers sync.WaitGroup
	for range runtime.GOMAXPROCS(0) {
		workers.Go(func() { s.run(work) })
	}
	go func() {
		defer close(done)
		workers.Wait()
	}()
	select {
	case <-done:
	case <-ctx.Done():
	}
}

type spread[Piece any] struct {
	mu        sync.Mutex
	changed   *sync.Cond
	waiting   []Piece
	busy      int
	isStopped bool
}

func (s *spread[Piece]) stop() {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.isStopped = true
	s.changed.Broadcast()
}

func (s *spread[Piece]) run(work func(Piece) []Piece) {
	s.mu.Lock()
	defer s.mu.Unlock()
	for {
		for len(s.waiting) == 0 && s.busy > 0 && !s.isStopped {
			s.changed.Wait()
		}
		if s.isStopped || len(s.waiting) == 0 {
			return
		}
		last := len(s.waiting) - 1
		piece := s.waiting[last]
		s.waiting = s.waiting[:last]
		s.busy++
		s.mu.Unlock()
		more := work(piece)
		s.mu.Lock()
		s.busy--
		s.waiting = append(s.waiting, more...)
		if len(more) > 1 || s.busy == 0 {
			s.changed.Broadcast()
		}
	}
}
