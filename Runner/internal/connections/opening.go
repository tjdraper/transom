package connections

import (
	"context"
	"path/filepath"
	"strings"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// hearOfOpening is for an app on this computer that has just connected. The connection an app copies files
// over isn't interactive, and shows nothing.
func (c *connection) hearOfOpening(kind string) {
	if kind == "app" && c.isInteractive {
		c.opening = c.server.Opening.Join(c.notify)
	}
}

func requestOpening(
	ctx context.Context, client *connection, asked *protocol.OpenRequest,
) (protocol.OpenRequestResult, *protocol.Error) {
	if !filepath.IsAbs(asked.Path) || strings.ContainsRune(asked.Path, 0) || asked.Line < 0 || asked.Column < 0 {
		return protocol.OpenRequestResult{}, protocol.InvalidParams()
	}
	request, refusal := client.server.Opening.Ask(ctx, *asked)
	if refusal != nil || !asked.UntilClosed {
		return protocol.OpenRequestResult{}, refusal
	}
	client.running.Go(func() {
		// The request's own context ends once it's been answered, which has to come first.
		<-ctx.Done()
		select {
		case isLost := <-request.Closed:
			client.notify("open/closed", protocol.OpenClosed{RequestID: request.ID, Lost: isLost})
		case <-client.ctx.Done():
			request.Forget()
		}
	})
	return protocol.OpenRequestResult{RequestID: request.ID}, nil
}

func takeOpening(_ context.Context, client *connection, asked *protocol.OpenRequestID) (protocol.Empty, *protocol.Error) {
	if client.opening == nil {
		return protocol.Empty{}, protocol.InvalidRequest()
	}
	return protocol.Empty{}, client.opening.Take(asked.RequestID)
}

func closeOpening(_ context.Context, client *connection, asked *protocol.OpenRequestID) (protocol.Empty, *protocol.Error) {
	if client.opening == nil {
		return protocol.Empty{}, protocol.InvalidRequest()
	}
	return protocol.Empty{}, client.opening.Close(asked.RequestID)
}
