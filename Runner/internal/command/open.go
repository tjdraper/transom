package command

import (
	"context"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// takenWithin is longer than the runner holds a request, so it's the runner that says no app came.
const takenWithin = 40 * time.Second

// errNoApp is for a command that isn't part of an app it could start.
var errNoApp = errors.New("Transom isn't open on this computer") //nolint:staticcheck,revive // It starts with the app's name.

// lastNumber is a line or a column at the end of an argument.
var lastNumber = regexp.MustCompile(`^(.+):([1-9][0-9]{0,8})$`)

// App is the one this command is part of.
type App interface {
	// Start opens it, and Show brings it forward once it's open.
	Start(ctx context.Context) error
	Show(ctx context.Context)
}

// Opening is what someone asks an app to open.
type Opening struct {
	// Arguments are paths, each with a line and a column after it if there are any.
	Arguments []string
	// UntilClosed waits until every one of them is closed.
	UntilClosed bool
}

// Open shows files and folders in the app.
func (c Command) Open(ctx context.Context, app App, opening Opening) error {
	requests := make([]protocol.OpenRequest, 0, len(opening.Arguments))
	for _, argument := range opening.Arguments {
		request, err := requestFor(argument, opening.UntilClosed)
		if err != nil {
			return err
		}
		requests = append(requests, request)
	}
	runner, err := c.local(ctx)
	if err != nil {
		return err
	}
	defer runner.close()
	var shown []string
	for _, request := range requests {
		id, err := show(ctx, runner, app, request)
		if err != nil {
			return err
		}
		shown = append(shown, id)
	}
	app.Show(ctx)
	if !opening.UntilClosed {
		return nil
	}
	return awaitClosing(ctx, runner, shown)
}

// show starts the app when it isn't open.
func show(ctx context.Context, runner *conversation, app App, request protocol.OpenRequest) (string, error) {
	ctx, cancel := context.WithTimeout(ctx, takenWithin)
	defer cancel()
	var taken protocol.OpenRequestResult
	err := runner.ask(ctx, "open/request", request, &taken)
	if !isNoApp(err) {
		return taken.RequestID, err
	}
	if err := app.Start(ctx); err != nil {
		return "", err
	}
	request.WaitForApp = true
	if err := runner.ask(ctx, "open/request", request, &taken); err != nil {
		if isNoApp(err) {
			return "", errors.New("Transom didn't answer") //nolint:staticcheck,revive // It starts with the app's name.
		}
		return "", err
	}
	return taken.RequestID, nil
}

func isNoApp(err error) bool {
	var refusal *protocol.Error
	return errors.As(err, &refusal) && refusal.Code == protocol.CodeNoApp
}

func awaitClosing(ctx context.Context, runner *conversation, shown []string) error {
	waiting := map[string]bool{}
	for _, id := range shown {
		waiting[id] = true
	}
	for len(waiting) > 0 {
		var closed protocol.OpenClosed
		if err := runner.hear(ctx, "open/closed", &closed); err != nil {
			return err
		}
		if waiting[closed.RequestID] && closed.Lost {
			// Whoever waits, such as Git, mustn't go on as if someone had finished with the file.
			return errors.New("Transom quit before the file was closed") //nolint:staticcheck,revive // It starts with the app's name.
		}
		delete(waiting, closed.RequestID)
	}
	return nil
}

// requestFor finds what an argument names. A file whose own name ends like a line number is that file.
func requestFor(argument string, untilClosed bool) (protocol.OpenRequest, error) {
	request := protocol.OpenRequest{Path: argument, UntilClosed: untilClosed}
	info, err := os.Stat(request.Path)
	// What a search prints can have another colon after the numbers.
	left := strings.TrimSuffix(argument, ":")
	for range 2 {
		parts := lastNumber.FindStringSubmatch(left)
		if !isMissing(err) || parts == nil {
			break
		}
		left = parts[1]
		// The pattern leaves only numbers that fit.
		number, _ := strconv.ParseInt(parts[2], 10, 64)
		request.Path, request.Line, request.Column = left, number, request.Line
		info, err = os.Stat(request.Path)
	}
	if isMissing(err) {
		return request, fmt.Errorf("there's no file, folder, or command named %q", argument)
	}
	// Any other failure is left for the app to show, since the runner may be allowed to read it.
	if err == nil && info.IsDir() {
		if untilClosed {
			return request, fmt.Errorf("%q is a folder, and only a file can be waited for", argument)
		}
		request.Line, request.Column = 0, 0
	}
	whole, err := filepath.Abs(request.Path)
	if err != nil {
		return request, errors.New("the folder this was run in is gone")
	}
	request.Path = whole
	return request, nil
}

func isMissing(err error) bool {
	return errors.Is(err, fs.ErrNotExist) || errors.Is(err, syscall.ENOTDIR)
}
