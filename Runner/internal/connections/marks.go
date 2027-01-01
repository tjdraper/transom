package connections

import (
	"strings"
	"sync"

	"github.com/tjdraper/transom/Runner/internal/comparing"
	"github.com/tjdraper/transom/Runner/internal/folders"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

// marksTogether is about how many bytes of names go in one message.
const marksTogether = 1 << 20

// marking tells one client which files differ from the last commit, in the folders it follows. A project
// is compared only while the client follows a folder in it.
type marking struct {
	watching *watchingFor
	// wake has room for one, so waking never waits.
	wake chan struct{}

	// forget are folders that were listed again, which the client is told of whether or not they changed.
	mu     sync.Mutex
	forget map[string]bool
	// listeners are by the projects' IDs.
	listeners map[string]*listeningTo

	// told is only for the goroutine that tells.
	told map[string]protocol.MarkedFolder
}

type listeningTo struct {
	*comparing.Listener

	project *opened
}

func newMarking(w *watchingFor) *marking {
	return &marking{
		watching: w, wake: make(chan struct{}, 1), forget: map[string]bool{},
		listeners: map[string]*listeningTo{}, told: map[string]protocol.MarkedFolder{},
	}
}

func (m *marking) wakeUp() {
	select {
	case m.wake <- struct{}{}:
	default:
	}
}

// listed is for folders that the client has just listed and follows.
func (m *marking) listed(asked []protocol.KnownFolder) {
	m.mu.Lock()
	defer m.mu.Unlock()
	for _, folder := range asked {
		m.forget[folder.Path] = true
	}
	m.wakeUp()
}

func (m *marking) hear(id string, change watching.TreeChange) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if listener := m.listeners[id]; listener != nil {
		listener.Hear(change)
	}
}

// run goes on until the connection ends.
func (m *marking) run() {
	defer m.listenOnlyTo(nil)
	for {
		select {
		case <-m.wake:
		case <-m.watching.client.ctx.Done():
			return
		}
		m.tell()
	}
}

func (m *marking) tell() {
	m.mu.Lock()
	for path := range m.forget {
		delete(m.told, path)
	}
	m.forget = map[string]bool{}
	m.mu.Unlock()

	followed := map[string][]folders.Followed{}
	projects := map[string]*opened{}
	isFollowed := map[string]bool{}
	for _, folder := range m.watching.folders.Followed() {
		isFollowed[folder.Path] = true
		m.watching.mu.Lock()
		id, project := m.watching.holding(folder.Real)
		m.watching.mu.Unlock()
		if project != nil {
			followed[id], projects[id] = append(followed[id], folder), project
		}
	}
	for path := range m.told {
		if !isFollowed[path] {
			delete(m.told, path)
		}
	}
	m.listenOnlyTo(projects)

	var next protocol.MarkedFolders
	size := 0
	for id, some := range followed {
		for _, folder := range some {
			changed, added, isReady := m.listeners[id].In(folder.Real)
			if !isReady {
				break
			}
			marked := protocol.MarkedFolder{Path: folder.Path, Changed: shown(changed), New: shown(added)}
			if before, wasTold := m.told[folder.Path]; wasTold && before.IsSame(marked) {
				continue
			}
			m.told[folder.Path] = marked
			next.Folders = append(next.Folders, marked)
			if size += marked.Size(); size > marksTogether {
				m.watching.client.notify("git/marked", next)
				next, size = protocol.MarkedFolders{}, 0
			}
		}
	}
	if len(next.Folders) > 0 {
		m.watching.client.notify("git/marked", next)
	}
}

// listenOnlyTo starts listening to the projects that are new, and stops for the others. Only the
// goroutine that tells changes the listeners.
func (m *marking) listenOnlyTo(projects map[string]*opened) {
	m.mu.Lock()
	defer m.mu.Unlock()
	for id, listener := range m.listeners {
		if projects[id] != listener.project {
			listener.Close()
			delete(m.listeners, id)
		}
	}
	for id, project := range projects {
		if m.listeners[id] == nil {
			listener := m.watching.client.server.Comparer.Listen(project.path, m.wakeUp)
			m.listeners[id] = &listeningTo{Listener: listener, project: project}
		}
	}
}

// shown are names as a listing has them.
func shown(names []string) []string {
	valid := make([]string, len(names))
	for i, name := range names {
		valid[i] = strings.ToValidUTF8(name, "\uFFFD")
	}
	return valid
}
