package service

import (
	"context"
	"errors"
)

// The app registers the runner on a Mac, since macOS then asks for access to folders in the app's
// name, and lists the runner under it in Login Items.
var errAppRunsRunner = errors.New("on a Mac, the app runs the runner. Open Transom and turn it on there")

// Install refuses on a Mac.
func Install(context.Context) error { return errAppRunsRunner }

// Uninstall refuses on a Mac.
func Uninstall(context.Context) error { return errAppRunsRunner }
