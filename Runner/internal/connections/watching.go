package connections

import (
	"context"
	"os"
	"path/filepath"
	"sync"

	"github.com/tjdraper/transom/Runner/internal/editorconfig"
	"github.com/tjdraper/transom/Runner/internal/folders"
	"github.com/tjdraper/transom/Runner/internal/projects"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/repositories"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

// watchingFor is what one client has open, and hears of. All of it ends with the connection.
type watchingFor struct {
	client  *connection
	folders *folders.Follower
	marks   *marking

	mu   sync.Mutex
	open map[string]*opened
}

// opened is a project the client has open.
type opened struct {
	listener *projects.Listener
	// forgetNames lets go of the names of its files, which are kept for searching.
	forgetNames func()
	path        string
	ctx         context.Context
	stop        context.CancelFunc
	// repositories are the ones it has asked for a file from, by their own folders, with how to stop
	// following each.
	repositories map[string]context.CancelFunc
	// isUnversioned is whether it asked for a file that was in none.
	isUnversioned bool
	isAwaiting    bool
	// editorConfig follows them once a file's have been asked for.
	editorConfig *editorconfig.Follower
}

func newWatchingFor(client *connection) *watchingFor {
	w := &watchingFor{client: client, open: map[string]*opened{}}
	w.folders = folders.NewFollower(client.server.Folders, client.server.Watcher, func(paths []string) {
		client.notify("folders/changed", protocol.Paths{Paths: paths})
	})
	w.marks = newMarking(w)
	return w
}

func (w *watchingFor) stop() {
	w.folders.Close()
	w.mu.Lock()
	open := w.open
	w.open = map[string]*opened{}
	w.mu.Unlock()
	for _, project := range open {
		project.close()
	}
}

func (o *opened) close() {
	o.stop()
	o.listener.Close()
	o.forgetNames()
}

func (w *watchingFor) openProject(ctx context.Context, id string) (protocol.Project, *protocol.Error) {
	server := w.client.server
	folder, refusal := server.Projects.Folder(id)
	if refusal != nil {
		return protocol.Project{}, refusal
	}
	hearOfNames, forgetNames := server.Names.Open(folder)
	listener, refusal := server.Projects.Open(ctx, id, func(change watching.TreeChange) {
		hearOfNames(change)
		w.hear(id, change)
	})
	if refusal != nil {
		forgetNames()
		return protocol.Project{}, refusal
	}
	project := &opened{
		listener: listener, forgetNames: forgetNames, path: listener.Project.Path, repositories: map[string]context.CancelFunc{},
	}
	project.ctx, project.stop = context.WithCancel(w.client.ctx)
	w.mu.Lock()
	before := w.open[id]
	w.open[id] = project
	w.mu.Unlock()
	if before != nil {
		before.close()
	}
	w.marks.wakeUp()
	return listener.Project, nil
}

func (w *watchingFor) closeProject(id string) {
	w.mu.Lock()
	project := w.open[id]
	delete(w.open, id)
	w.mu.Unlock()
	if project != nil {
		project.close()
		w.marks.wakeUp()
	}
}

// hear acts on a change somewhere in an open project.
func (w *watchingFor) hear(id string, change watching.TreeChange) {
	w.marks.hear(id, change)
	if change.Event != watching.RulesChanged {
		return
	}
	w.folders.RulesChanged(change.Folder)
	repository, found := repositories.At(change.Folder)
	if !found {
		w.awaitRepository(id, change.Folder)
		return
	}
	w.hearOfRepository(id, repository)
}

// hearOfRepository is for one that's new, or that may have other rules now.
func (w *watchingFor) hearOfRepository(id string, repository repositories.Repository) {
	w.mu.Lock()
	isNews := false
	if project := w.open[id]; project != nil {
		// It may be a new repository, in place of a deleted one. Asking again follows it again.
		unfollow := project.repositories[repository.Own]
		if unfollow != nil {
			unfollow()
			delete(project.repositories, repository.Own)
		}
		isNews = project.isUnversioned || unfollow != nil
		project.isUnversioned = false
	}
	w.mu.Unlock()
	if isNews {
		w.client.notify("git/changed", protocol.ProjectID{ProjectID: id})
	}
}

// awaitRepository waits for Git to finish making a repository, since its folder is there first.
func (w *watchingFor) awaitRepository(id, folder string) {
	w.mu.Lock()
	defer w.mu.Unlock()
	project := w.open[id]
	if project == nil || !project.isUnversioned || project.isAwaiting {
		return
	}
	changed := make(chan struct{}, 1)
	stop, err := w.client.server.Watcher.Folder(filepath.Join(folder, ".git"), func(watching.FolderEvent) {
		select {
		case changed <- struct{}{}:
		default:
		}
	})
	if err != nil {
		// Most folders whose rules change have none.
		return
	}
	project.isAwaiting = true
	go func() {
		defer stop()
		defer func() {
			w.mu.Lock()
			defer w.mu.Unlock()
			project.isAwaiting = false
		}()
		for {
			if repository, found := repositories.At(folder); found {
				w.hearOfRepository(id, repository)
				return
			}
			if _, err := os.Stat(filepath.Join(folder, ".git")); err != nil {
				return
			}
			select {
			case <-changed:
			case <-project.ctx.Done():
				return
			}
		}
	}()
}

// readCommitted answers git/committed, and tells the client from then on when the answer may have
// changed, if the file is in a project it has open.
func (w *watchingFor) readCommitted(ctx context.Context, path string) (protocol.CommittedText, *protocol.Error) {
	commits := w.client.server.Commits
	repository, found, refusal := commits.Find(ctx, path)
	if refusal != nil {
		return protocol.CommittedText{}, refusal
	}
	// It's followed before it's read, so a commit in between isn't missed.
	w.followRepository(path, repository, found)
	if !found {
		return protocol.CommittedText{State: "noRepository"}, nil
	}
	return commits.Read(ctx, repository, path)
}

func (w *watchingFor) followRepository(path string, repository repositories.Repository, found bool) {
	w.mu.Lock()
	defer w.mu.Unlock()
	id, project := w.holding(path)
	if project == nil {
		return
	}
	if !found {
		project.isUnversioned = true
		return
	}
	if _, isFollowed := project.repositories[repository.Own]; isFollowed {
		return
	}
	following, unfollow := context.WithCancel(project.ctx)
	project.repositories[repository.Own] = unfollow
	w.client.server.Commits.Follow(following, w.client.server.Watcher, repository, w.client.server.Log, func() {
		w.client.notify("git/changed", protocol.ProjectID{ProjectID: id})
	})
}

// readEditorConfig answers editorConfig/read, and tells the client from then on when the answer may
// have changed, if the file is in a project it has open.
func (w *watchingFor) readEditorConfig(ctx context.Context, path string) (protocol.EditorConfigFiles, *protocol.Error) {
	// They're followed before they're read, so a change in between isn't missed.
	if follower := w.editorConfigFollower(path); follower != nil {
		follower.Add(ctx, path)
	}
	return w.client.server.EditorConfig.Read(ctx, path)
}

func (w *watchingFor) editorConfigFollower(path string) *editorconfig.Follower {
	w.mu.Lock()
	defer w.mu.Unlock()
	id, project := w.holding(path)
	if project == nil {
		return nil
	}
	if project.editorConfig == nil {
		server := w.client.server
		project.editorConfig = server.EditorConfig.Follow(project.ctx, server.Watcher, project.path, server.Log, func() {
			w.client.notify("editorConfig/changed", protocol.ProjectID{ProjectID: id})
		})
	}
	return project.editorConfig
}

// holding is the innermost open project that path is in, if any. It needs the lock.
func (w *watchingFor) holding(path string) (id string, project *opened) {
	for candidate, open := range w.open {
		if watching.IsWithin(open.path, filepath.Clean(path)) && (project == nil || len(open.path) > len(project.path)) {
			id, project = candidate, open
		}
	}
	return id, project
}

// openFolders are the folders of the projects the client has open, by the projects' IDs.
func (w *watchingFor) openFolders() map[string]string {
	w.mu.Lock()
	defer w.mu.Unlock()
	folders := map[string]string{}
	for id, project := range w.open {
		folders[id] = project.path
	}
	return folders
}
