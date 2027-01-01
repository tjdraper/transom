package connections

import (
	"bytes"
	"context"
	"encoding/json"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

type handler func(ctx context.Context, client *connection, params any) (any, *protocol.Error)

// handlers are the requests a client can make once it has said hello.
var handlers = map[string]handler{
	"health":              handled(nothing),
	"ping":                handled(nothing),
	"runner/status":       handled(status),
	"runner/setListeners": handled(setListeners),
	"pairing/open":        handled(openPairing),
	"pairing/close":       handled(closePairing),
	"pairing/setPassword": handled(setPairingPassword),
	"devices/list":        handled(listDevices),
	"devices/revoke":      handled(revokeDevice),
	"projects/list":       handled(listProjects),
	"projects/add":        handled(addProject),
	"projects/remove":     handled(removeProject),
	"projects/open":       handled(openProject),
	"projects/close":      handled(closeProject),
	"folders/list":        handled(listFolders),
	"folders/unfollow":    handled(unfollowFolders),
	"files/create":        changing(createFile),
	"files/look":          handled(lookAtFile),
	"files/undoAdding":    changing(undoAdding),
	"files/duplicate":     changing(duplicateFile),
	"files/delete":        changing(deleteFiles),
	"files/read":          handled(readFile),
	"git/committed":       handled(readCommitted),
	"editorConfig/read":   handled(readEditorConfig),
	"search/files":        handled(searchFiles),
	"search/text":         handled(searchText),
	"question/answer":     handled(answerQuestion),
	"open/request":        handled(requestOpening),
	"open/take":           handled(takeOpening),
	"open/close":          handled(closeOpening),
}

// handled gives a request's handler its own type of parameters, which protocol.Messages decides.
func handled[Params, Result any](
	handle func(context.Context, *connection, *Params) (Result, *protocol.Error),
) handler {
	return func(ctx context.Context, client *connection, params any) (any, *protocol.Error) {
		typed, ok := params.(*Params)
		if !ok {
			return nil, protocol.Failed()
		}
		return handle(ctx, client, typed)
	}
}

// changing is for a request that changes files, which goes on once it has started, even when the client
// cancels it or leaves.
func changing[Params, Result any](
	handle func(context.Context, *connection, *Params) (Result, *protocol.Error),
) handler {
	inner := handled(handle)
	return func(ctx context.Context, client *connection, params any) (any, *protocol.Error) {
		return inner(context.WithoutCancel(ctx), client, params)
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

func nothing(context.Context, *connection, *protocol.Empty) (protocol.Empty, *protocol.Error) {
	return protocol.Empty{}, nil
}

func status(ctx context.Context, client *connection, _ *protocol.Empty) (protocol.Status, *protocol.Error) {
	server := client.server
	return protocol.Status{
		Runner: server.Runner, KeyHash: server.keyHash(), Home: server.Home, Presence: server.Presence.Kind(ctx),
		Listeners: server.Network.Status(), HasTrash: server.Files.HasTrash(),
	}, nil
}

func listProjects(ctx context.Context, client *connection, _ *protocol.Empty) (protocol.ProjectList, *protocol.Error) {
	return protocol.ProjectList{Projects: client.server.Projects.List(ctx)}, nil
}

func addProject(ctx context.Context, client *connection, asked *protocol.Path) (protocol.AddProjectResult, *protocol.Error) {
	added, refusal := client.server.Projects.Add(ctx, asked.Path)
	return protocol.AddProjectResult{Project: added}, refusal
}

func removeProject(_ context.Context, client *connection, asked *protocol.ProjectID) (protocol.Empty, *protocol.Error) {
	folder, refusal := client.server.Projects.Folder(asked.ProjectID)
	if refusal != nil {
		return protocol.Empty{}, refusal
	}
	if len(client.server.unsavedIn(&folder)) > 0 {
		return protocol.Empty{}, protocol.HasUnsavedEdits()
	}
	return protocol.Empty{}, client.server.Projects.Remove(asked.ProjectID)
}

func openProject(ctx context.Context, client *connection, asked *protocol.ProjectID) (protocol.OpenProjectResult, *protocol.Error) {
	opened, refusal := client.watching.openProject(ctx, asked.ProjectID)
	if refusal != nil {
		return protocol.OpenProjectResult{}, refusal
	}
	unsaved := client.server.unsavedIn(&opened.Path)
	client.unsaved.remember(asked.ProjectID, unsaved)
	return protocol.OpenProjectResult{Project: opened, Unsaved: unsaved}, nil
}

func closeProject(_ context.Context, client *connection, asked *protocol.ProjectID) (protocol.Empty, *protocol.Error) {
	client.watching.closeProject(asked.ProjectID)
	return protocol.Empty{}, nil
}

func listFolders(ctx context.Context, client *connection, asked *protocol.ListFolders) (protocol.ListFoldersResult, *protocol.Error) {
	listed, refusal := client.watching.folders.List(ctx, *asked)
	if refusal == nil && asked.Follow {
		client.watching.marks.listed(asked.Folders)
	}
	return listed, refusal
}

func unfollowFolders(_ context.Context, client *connection, asked *protocol.Paths) (protocol.Empty, *protocol.Error) {
	client.watching.folders.Unfollow(asked.Paths)
	client.watching.marks.wakeUp()
	return protocol.Empty{}, nil
}

func createFile(ctx context.Context, client *connection, asked *protocol.CreateFile) (protocol.Empty, *protocol.Error) {
	return protocol.Empty{}, client.server.Files.Create(ctx, *asked)
}

func duplicateFile(ctx context.Context, client *connection, asked *protocol.DuplicateFile) (protocol.Empty, *protocol.Error) {
	return protocol.Empty{}, client.server.Files.Duplicate(ctx, *asked)
}

func deleteFiles(ctx context.Context, client *connection, asked *protocol.DeleteFiles) (protocol.DeleteFilesResult, *protocol.Error) {
	return client.server.Files.Delete(ctx, *asked)
}

func readFile(ctx context.Context, client *connection, asked *protocol.ReadFile) (protocol.ReadFileResult, *protocol.Error) {
	return client.server.Files.Read(ctx, *asked)
}

func lookAtFile(ctx context.Context, client *connection, asked *protocol.Path) (protocol.LookResult, *protocol.Error) {
	result, refusal := client.server.Files.Look(ctx, asked.Path)
	if refusal == nil {
		result.Unsaved = client.server.Documents.HasEdits(asked.Path)
	}
	return result, refusal
}

func undoAdding(ctx context.Context, client *connection, asked *protocol.UndoAdding) (protocol.DeleteFilesResult, *protocol.Error) {
	return client.server.Files.UndoAdding(ctx, *asked)
}

func readCommitted(ctx context.Context, client *connection, asked *protocol.Path) (protocol.CommittedText, *protocol.Error) {
	return client.watching.readCommitted(ctx, asked.Path)
}

func readEditorConfig(ctx context.Context, client *connection, asked *protocol.Path) (protocol.EditorConfigFiles, *protocol.Error) {
	return client.watching.readEditorConfig(ctx, asked.Path)
}
