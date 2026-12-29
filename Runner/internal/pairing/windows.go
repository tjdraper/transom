// Package pairing is the window in which a new device can pair (Protocol/spec.md §5).
package pairing

import (
	"crypto/rand"
	"crypto/subtle"
	"encoding/base64"
	"sync"
	"time"
)

const lifetime = 5 * time.Minute

// Window is open until it's used, it expires, or whoever opened it closes it or leaves.
type Window struct {
	ID        string
	Token     string
	ExpiresAt time.Time
	// Opener is who hears of the device that pairs.
	Opener any
}

// Windows holds the one window that can be open. It's kept only in memory.
type Windows struct {
	Now func() time.Time

	mu   sync.Mutex
	open *Window
}

// NewWindows starts with none open.
func NewWindows() *Windows {
	return &Windows{Now: time.Now}
}

// Open opens a window, in place of any that's open.
func (w *Windows) Open(opener any) Window {
	token := make([]byte, 32)
	// It never fails, by its documentation.
	_, _ = rand.Read(token)
	w.mu.Lock()
	defer w.mu.Unlock()
	w.open = &Window{
		ID: "pw_" + rand.Text()[:12], Token: base64.StdEncoding.EncodeToString(token),
		ExpiresAt: w.Now().UTC().Truncate(time.Second).Add(lifetime), Opener: opener,
	}
	return *w.open
}

// Close closes a window, if it's still open.
func (w *Windows) Close(id string) {
	w.mu.Lock()
	defer w.mu.Unlock()
	if w.open != nil && w.open.ID == id {
		w.open = nil
	}
}

// Left closes the window opener opened, if it's still open.
func (w *Windows) Left(opener any) {
	w.mu.Lock()
	defer w.mu.Unlock()
	if w.open != nil && w.open.Opener == opener {
		w.open = nil
	}
}

// Fits reports whether token opens the window, without using it.
func (w *Windows) Fits(token string) bool {
	w.mu.Lock()
	defer w.mu.Unlock()
	return w.fits(token)
}

// Use closes the window that token opens, so it works once.
func (w *Windows) Use(token string) (Window, bool) {
	w.mu.Lock()
	defer w.mu.Unlock()
	if !w.fits(token) {
		return Window{}, false
	}
	used := *w.open
	w.open = nil
	return used, true
}

// fits needs the lock.
func (w *Windows) fits(token string) bool {
	if w.open != nil && !w.Now().Before(w.open.ExpiresAt) {
		w.open = nil
	}
	return w.open != nil && subtle.ConstantTimeCompare([]byte(w.open.Token), []byte(token)) == 1
}
