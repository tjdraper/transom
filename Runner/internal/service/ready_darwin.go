package service

import "context"

// tellReady does nothing, since launchd waits for nobody.
func tellReady(context.Context) error { return nil }
