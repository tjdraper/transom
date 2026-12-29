package connections

import (
	"context"
	"time"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

type requestIDKey struct{}

// requestID is the ID of the request that ctx is for.
func requestID(ctx context.Context) int64 {
	id, _ := ctx.Value(requestIDKey{}).(int64)
	return id
}

func searchFiles(ctx context.Context, client *connection, asked *protocol.SearchFiles) (protocol.SearchFilesResult, *protocol.Error) {
	server := client.server
	folder, refusal := server.Projects.Folder(asked.ProjectID)
	if refusal != nil {
		return protocol.SearchFilesResult{}, refusal
	}
	recent := server.Documents.Recent(func(path string) bool { return watching.IsWithin(folder, path) })
	return server.Names.Find(ctx, folder, *asked, recent)
}

func searchText(ctx context.Context, client *connection, asked *protocol.SearchText) (protocol.SearchTextResult, *protocol.Error) {
	server := client.server
	folder, refusal := server.Projects.Folder(asked.ProjectID)
	if refusal != nil {
		return protocol.SearchTextResult{}, refusal
	}
	started := time.Now()
	id := requestID(ctx)
	result, refusal := server.Texts.Search(ctx, folder, *asked, func(files []protocol.FoundText) {
		client.notify("search/found", protocol.SearchFound{ID: id, Files: files})
	})
	if refusal == nil {
		server.Log.Info("searched a project's text", "files", result.Files, "matches", result.Matches, "limited", result.Limited,
			"took", time.Since(started).Round(time.Millisecond))
	}
	return result, refusal
}
