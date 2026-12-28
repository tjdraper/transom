package connections

import (
	"bytes"
	"context"
	"encoding/json"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

type handler func(ctx context.Context, server *Server, params any) (any, *protocol.Error)

// handlers are the requests a client can make once it has said hello.
var handlers = map[string]handler{
	"health":        handled(nothing),
	"ping":          handled(nothing),
	"runner/status": handled(status),
	"folders/list":  handled(listFolders),
}

// handled gives a request's handler its own type of parameters, which protocol.Messages decides.
func handled[Params, Result any](
	handle func(context.Context, *Server, *Params) (Result, *protocol.Error),
) handler {
	return func(ctx context.Context, server *Server, params any) (any, *protocol.Error) {
		typed, ok := params.(*Params)
		if !ok {
			return nil, protocol.Failed()
		}
		return handle(ctx, server, typed)
	}
}

// readParams decodes a known message's parameters.
func readParams(envelope protocol.Envelope) (any, *protocol.Error) {
	message, ok := protocol.LookUp(envelope.Method)
	if !ok {
		return nil, protocol.MethodNotFound()
	}
	params := message.NewParams()
	if len(envelope.Params) == 0 {
		return params, nil
	}
	if !bytes.HasPrefix(envelope.Params, []byte("{")) {
		return nil, protocol.InvalidRequest()
	}
	if err := json.Unmarshal(envelope.Params, params); err != nil {
		return nil, protocol.InvalidParams()
	}
	return params, nil
}

func nothing(context.Context, *Server, *protocol.Empty) (protocol.Empty, *protocol.Error) {
	return protocol.Empty{}, nil
}

func status(_ context.Context, server *Server, _ *protocol.Empty) (protocol.Status, *protocol.Error) {
	return protocol.Status{
		Runner: server.Runner, Home: server.Home, Presence: server.Presence, Listeners: []protocol.Listener{},
	}, nil
}

func listFolders(
	ctx context.Context, server *Server, asked *protocol.ListFolders,
) (protocol.ListFoldersResult, *protocol.Error) {
	return server.Folders.ListAll(ctx, *asked)
}
