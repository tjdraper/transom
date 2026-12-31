// Package opening passes the files that the transom command is asked to open on to an app
// (Protocol/spec.md §15).
package opening

import (
	"context"
	"crypto/rand"
	"log/slog"
	"slices"
	"sync"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

const (
	// TakenWithin is how long a file waits for an app to say it will show it.
	TakenWithin = 30 * time.Second

	// rememberedAtMost is how many taken requests a slower app can still be told about.
	rememberedAtMost = 100
)

// Desk is every file that an app has been asked to show, until one does, or until it's closed.
type Desk struct {
	log         *slog.Logger
	takenWithin time.Duration

	mu      sync.Mutex
	apps    map[*App]struct{}
	waiting []*Request
	shown   []*Request
	taken   []string
}

// App is one that can show files.
type App struct {
	desk   *Desk
	notify func(method string, params any)
}

// Request is a file that an app was asked to show.
type Request struct {
	ID string
	// Closed gets one value once the file is closed: whether the app was gone before that.
	Closed <-chan bool

	desk      *Desk
	requested protocol.OpenRequested
	taken     chan struct{}
	closed    chan bool
	app       *App
}

// NewDesk makes an empty desk. A file waits for takenWithin at most.
func NewDesk(log *slog.Logger, takenWithin time.Duration) *Desk {
	return &Desk{log: log, takenWithin: takenWithin, apps: map[*App]struct{}{}}
}

// Join offers an app every file that's waiting, and the ones that come, until it leaves. notify must not
// wait for it.
func (d *Desk) Join(notify func(method string, params any)) *App {
	app := &App{desk: d, notify: notify}
	d.mu.Lock()
	defer d.mu.Unlock()
	d.apps[app] = struct{}{}
	for _, request := range d.waiting {
		notify("open/requested", request.requested)
	}
	return app
}

// Ask returns once an app has taken the file. Whoever asked for UntilClosed then has to wait for Closed,
// or to Forget the request.
func (d *Desk) Ask(ctx context.Context, asked protocol.OpenRequest) (*Request, *protocol.Error) {
	closed := make(chan bool, 1)
	request := &Request{
		ID: "o_" + rand.Text()[:16], Closed: closed, desk: d, taken: make(chan struct{}), closed: closed,
	}
	request.requested = protocol.OpenRequested{
		RequestID: request.ID, Path: asked.Path, Line: asked.Line, Column: asked.Column, UntilClosed: asked.UntilClosed,
	}
	d.mu.Lock()
	if len(d.apps) == 0 && !asked.WaitForApp {
		d.mu.Unlock()
		return nil, protocol.NoApp()
	}
	d.waiting = append(d.waiting, request)
	for app := range d.apps {
		app.notify("open/requested", request.requested)
	}
	d.log.Info("asked for a file to be opened", "apps", len(d.apps), "untilClosed", asked.UntilClosed)
	d.mu.Unlock()

	late := time.NewTimer(d.takenWithin)
	defer late.Stop()
	refusal := protocol.NoApp()
	select {
	case <-request.taken:
		return request, nil
	case <-late.C:
		d.log.Warn("no app took a file")
	case <-ctx.Done():
		refusal = protocol.Cancelled()
	}
	d.mu.Lock()
	isWaiting := slices.Contains(d.waiting, request)
	d.waiting = without(d.waiting, request)
	d.mu.Unlock()
	if !isWaiting && ctx.Err() == nil {
		// It was taken just as the time was up.
		return request, nil
	}
	request.Forget()
	return nil, refusal
}

// Forget is for a file that nobody waits for any more.
func (r *Request) Forget() {
	r.desk.mu.Lock()
	defer r.desk.mu.Unlock()
	r.desk.shown = without(r.desk.shown, r)
}

// Take says that the app will show a file. The first app gets it.
func (a *App) Take(id string) *protocol.Error {
	d := a.desk
	d.mu.Lock()
	defer d.mu.Unlock()
	index := slices.IndexFunc(d.waiting, func(request *Request) bool { return request.ID == id })
	if index < 0 {
		if slices.Contains(d.taken, id) {
			return protocol.AlreadyAnswered()
		}
		return notFound()
	}
	request := d.waiting[index]
	d.waiting = slices.Delete(d.waiting, index, index+1)
	if len(d.taken) == rememberedAtMost {
		d.taken = slices.Delete(d.taken, 0, 1)
	}
	d.taken = append(d.taken, id)
	if request.requested.UntilClosed {
		request.app = a
		d.shown = append(d.shown, request)
	}
	close(request.taken)
	return nil
}

// Close says that nothing in the app shows the file any more.
func (a *App) Close(id string) *protocol.Error {
	d := a.desk
	d.mu.Lock()
	defer d.mu.Unlock()
	index := slices.IndexFunc(d.shown, func(request *Request) bool { return request.ID == id && request.app == a })
	if index < 0 {
		return notFound()
	}
	d.shown[index].closed <- false
	d.shown = slices.Delete(d.shown, index, index+1)
	return nil
}

// Leave is for an app whose connection has ended. Nobody has said they're done with what it still showed.
func (a *App) Leave() {
	d := a.desk
	d.mu.Lock()
	defer d.mu.Unlock()
	delete(d.apps, a)
	d.shown = slices.DeleteFunc(d.shown, func(request *Request) bool {
		if request.app != a {
			return false
		}
		d.log.Warn("an app left before a file it showed was closed")
		request.closed <- true
		return true
	})
}

func without(requests []*Request, gone *Request) []*Request {
	return slices.DeleteFunc(requests, func(request *Request) bool { return request == gone })
}

func notFound() *protocol.Error {
	return protocol.NotFound("request", "Nothing waits for that file.")
}
