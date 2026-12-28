// Package addresses hears from the system when the computer's network addresses change.
package addresses

// signal wakes whoever reads changes, once for however many come before it's read.
func signal(changes chan<- struct{}) {
	select {
	case changes <- struct{}{}:
	default:
	}
}
