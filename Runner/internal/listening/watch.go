package listening

import "context"

// watch hears of the computer's addresses changing, only while one that can come and go is chosen.
type watch struct {
	listeners *Listeners
	changes   <-chan struct{}
	cancel    context.CancelFunc
	// isBlind is whether the system can't say when they change, so they have to be looked at.
	isBlind bool
}

func (w *watch) follow(ctx context.Context, isWanted bool) {
	if !isWanted {
		w.stop()
		return
	}
	if w.changes != nil || w.isBlind {
		return
	}
	watching, cancel := context.WithCancel(ctx)
	changes, err := w.listeners.Watch(watching)
	if err != nil {
		cancel()
		w.isBlind = true
		w.listeners.Log.Warn("couldn't watch this computer's addresses", "error", err)
		return
	}
	w.changes, w.cancel = changes, cancel
}

func (w *watch) stop() {
	if w.cancel != nil {
		w.cancel()
	}
	w.changes, w.cancel, w.isBlind = nil, nil, false
}

// ended is for a watch that stopped by itself.
func (w *watch) ended(ctx context.Context) {
	w.stop()
	if ctx.Err() == nil {
		w.isBlind = true
		w.listeners.Log.Warn("watching this computer's addresses stopped")
	}
}
