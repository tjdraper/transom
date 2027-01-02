package service

import (
	"context"
	"errors"

	"github.com/tjdraper/transom/Runner/internal/presence"
)

// The app registers the runner on a Mac, since macOS then asks for access to folders in the app's
// name, and lists the runner under it in Login Items.
var errAppRunsRunner = errors.New("on a Mac, the app runs the runner. Open Transom and turn it on there")

// Install refuses on a Mac.
func Install(context.Context, presence.Terminal) error { return errAppRunsRunner }

// Uninstall refuses on a Mac.
func Uninstall(context.Context) error { return errAppRunsRunner }

// Restart finds no service here, since the app restarts the runner it brought.
func Restart(context.Context, string) (bool, error) { return false, nil }
