package pairing

import (
	"testing"
	"time"
)

func TestATokenWorksOnceWhileItsWindowIsOpen(t *testing.T) {
	now := time.Date(2026, 12, 11, 15, 0, 0, 0, time.UTC)
	tests := map[string]struct {
		before func(*Windows, Window)
		want   bool
	}{
		"while it's open":         {func(*Windows, Window) {}, true},
		"after it's used":         {func(w *Windows, opened Window) { w.Use(opened.Token) }, false},
		"after it's closed":       {func(w *Windows, opened Window) { w.Close(opened.ID) }, false},
		"after its opener left":   {func(w *Windows, _ Window) { w.Left("sam") }, false},
		"after someone else left": {func(w *Windows, _ Window) { w.Left("alex") }, true},
		"after another is closed": {func(w *Windows, _ Window) { w.Close("pw_other") }, true},
		"after another is opened": {func(w *Windows, _ Window) { w.Open("alex") }, false},
		"just before it expires": {func(w *Windows, _ Window) {
			w.Now = func() time.Time { return now.Add(lifetime - time.Second) }
		}, true},
		"once it has expired": {func(w *Windows, _ Window) {
			w.Now = func() time.Time { return now.Add(lifetime) }
		}, false},
	}
	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			// Arrange
			windows := NewWindows()
			windows.Now = func() time.Time { return now }
			opened := windows.Open("sam")
			test.before(windows, opened)

			// Act
			fits := windows.Fits(opened.Token)
			used, ok := windows.Use(opened.Token)

			// Assert
			if fits != test.want || ok != test.want {
				t.Errorf("got %v, then %v", fits, ok)
			}
			if ok && used.Opener != "sam" {
				t.Errorf("its opener is %v", used.Opener)
			}
		})
	}
}

func TestAWrongTokenLeavesTheWindowOpen(t *testing.T) {
	// Arrange
	windows := NewWindows()
	opened := windows.Open("sam")

	// Act
	_, wrong := windows.Use("wrong")
	_, empty := windows.Use("")
	_, right := windows.Use(opened.Token)

	// Assert
	if wrong || empty || !right {
		t.Errorf("got %v, %v, and %v for the right one", wrong, empty, right)
	}
}
