// Package projects keeps the list of projects, and watches the ones that are open.
package projects

import (
	"context"
	"crypto/rand"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"log/slog"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/tjdraper/transom/Runner/internal/access"
	"github.com/tjdraper/transom/Runner/internal/ignoring"
	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/spelling"
	"github.com/tjdraper/transom/Runner/internal/watching"
)

// The states of §7 of the spec.
const (
	ready       = "ready"
	missing     = "missing"
	needsAccess = "needsAccess"
)

// Store is every project, kept in the runner's data folder.
type Store struct {
	access  *access.Access
	watcher *watching.Watcher
	rules   *ignoring.Finder
	log     *slog.Logger
	file    string

	mu       sync.Mutex
	projects []saved
	// refused are the projects macOS kept the runner out of the last time one was opened.
	refused map[string]bool
	open    map[string]*openProject
	changed func()

	watching sync.WaitGroup
}

type saved struct {
	ID       string    `json:"id"`
	Path     string    `json:"path"`
	OpenedAt time.Time `json:"openedAt"`
}

type savedFile struct {
	Projects []saved `json:"projects"`
}

// Options are what a store needs.
type Options struct {
	DataFolder string
	Access     *access.Access
	Watcher    *watching.Watcher
	Log        *slog.Logger
}

// Load reads the projects. A list that can't be understood is set aside rather than written over.
func Load(options Options) (*Store, error) {
	s := &Store{
		access: options.Access, watcher: options.Watcher, log: options.Log,
		file:    filepath.Join(options.DataFolder, "projects.json"),
		refused: map[string]bool{}, open: map[string]*openProject{}, changed: func() {},
	}
	text, err := os.ReadFile(s.file)
	if errors.Is(err, fs.ErrNotExist) {
		return s, nil
	}
	if err != nil {
		return nil, fmt.Errorf("reading the projects: %w", withoutPath(err))
	}
	var file savedFile
	if err := json.Unmarshal(text, &file); err != nil {
		aside := fmt.Sprintf("%s.damaged-%d", s.file, time.Now().Unix())
		if err := os.Rename(s.file, aside); err != nil {
			return nil, fmt.Errorf("setting aside a damaged list of projects: %w", withoutPath(err))
		}
		s.log.Error("the list of projects was damaged, so it was set aside")
		return s, nil
	}
	s.projects = file.Projects
	return s, nil
}

// WhenChanged sets what to call when the list changes. It's called with nothing locked.
func (s *Store) WhenChanged(changed func()) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.changed = changed
}

// Wait returns once nothing is watched any more, after everyone has closed their projects.
func (s *Store) Wait() {
	s.watching.Wait()
}

// UseRules sets the rules that open projects are watched by.
func (s *Store) UseRules(rules *ignoring.Finder) {
	s.rules = rules
}

// Folders are the projects' folders.
func (s *Store) Folders() []string {
	s.mu.Lock()
	defer s.mu.Unlock()
	folders := make([]string, 0, len(s.projects))
	for _, project := range s.projects {
		folders = append(folders, project.Path)
	}
	return folders
}

// Folder is a project's folder.
func (s *Store) Folder(id string) (string, *protocol.Error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	index := s.find(id)
	if index < 0 {
		return "", noProject()
	}
	return s.projects[index].Path, nil
}

// List is every project, the most recently opened first.
func (s *Store) List(ctx context.Context) []protocol.Project {
	s.mu.Lock()
	projects := slices.Clone(s.projects)
	s.mu.Unlock()
	slices.SortStableFunc(projects, func(a, b saved) int { return b.OpenedAt.Compare(a.OpenedAt) })
	described := make([]protocol.Project, len(projects))
	// One on a disk that doesn't answer mustn't hold up the others.
	var looking sync.WaitGroup
	for i, project := range projects {
		looking.Go(func() { described[i] = s.describe(ctx, project) })
	}
	looking.Wait()
	return described
}

func (s *Store) describe(ctx context.Context, project saved) protocol.Project {
	described := protocol.Project{
		ProjectID: project.ID, Path: project.Path, Name: filepath.Base(project.Path), OpenedAt: project.OpenedAt, State: ready,
	}
	s.mu.Lock()
	isRefused, open := s.refused[project.ID], s.open[project.ID]
	s.mu.Unlock()
	if open != nil {
		described.NotWatched = open.notWatched()
	}
	// Looking at the folder from outside doesn't make macOS ask about it.
	isThere, refusal := access.Read(ctx, s.access, project.Path, func() (bool, error) { return isFolder(project.Path), nil })
	switch {
	case refusal != nil || (isThere && isRefused):
		described.State = needsAccess
	case !isThere:
		described.State = missing
	}
	return described
}

func isFolder(path string) bool {
	info, err := os.Stat(path)
	return err == nil && info.IsDir()
}

// Add makes a project of the folder at path, or finds the one that's there.
func (s *Store) Add(ctx context.Context, path string) (protocol.Project, *protocol.Error) {
	if !filepath.IsAbs(path) || strings.ContainsRune(path, 0) {
		return protocol.Project{}, protocol.InvalidParams()
	}
	if refusal := s.access.Reach(ctx, path); refusal != nil {
		return protocol.Project{}, refusal
	}
	folder, refusal := access.Read(ctx, s.access, path, func() (string, error) {
		info, err := os.Stat(path)
		if err != nil {
			return "", err
		}
		if !info.IsDir() {
			return "", protocol.Unreadable("wrongKind", "That isn't a folder.")
		}
		return spelling.Of(path)
	})
	if refusal != nil {
		return protocol.Project{}, refusal
	}

	s.mu.Lock()
	index := slices.IndexFunc(s.projects, func(p saved) bool { return p.Path == folder })
	if index >= 0 {
		found := s.projects[index]
		s.mu.Unlock()
		return s.describe(ctx, found), nil
	}
	added := saved{ID: "p_" + rand.Text()[:12], Path: folder, OpenedAt: time.Now().UTC()}
	refusal = s.save(append(slices.Clone(s.projects), added))
	changed := s.changed
	s.mu.Unlock()
	if refusal != nil {
		return protocol.Project{}, refusal
	}
	s.log.Info("a project was added")
	changed()
	return s.describe(ctx, added), nil
}

// Remove forgets a project, and never touches its files.
func (s *Store) Remove(id string) *protocol.Error {
	s.mu.Lock()
	index := s.find(id)
	if index < 0 {
		s.mu.Unlock()
		return noProject()
	}
	if refusal := s.save(slices.Delete(slices.Clone(s.projects), index, index+1)); refusal != nil {
		s.mu.Unlock()
		return refusal
	}
	open, changed := s.open[id], s.changed
	delete(s.open, id)
	delete(s.refused, id)
	s.mu.Unlock()
	if open != nil {
		open.stop()
	}
	s.log.Info("a project was removed")
	changed()
	return nil
}

// find needs the lock.
func (s *Store) find(id string) int {
	return slices.IndexFunc(s.projects, func(p saved) bool { return p.ID == id })
}

// save needs the lock. It changes nothing when the new list can't be written.
func (s *Store) save(projects []saved) *protocol.Error {
	text, err := json.MarshalIndent(savedFile{Projects: projects}, "", "  ")
	if err == nil {
		err = replaceFile(s.file, append(text, '\n'))
	}
	if err != nil {
		s.log.Error("the list of projects couldn't be written", "error", withoutPath(err))
		return s.access.WriteRefusal(s.file, err)
	}
	s.projects = projects
	return nil
}

// replaceFile leaves either the old file or the new one, even if the power goes out.
func replaceFile(path string, text []byte) error {
	next, err := os.CreateTemp(filepath.Dir(path), "projects-*")
	if err != nil {
		return err //nolint:wrapcheck // The caller says what failed.
	}
	_, err = next.Write(text)
	if err == nil {
		err = next.Sync()
	}
	if closed := next.Close(); err == nil {
		err = closed
	}
	if err == nil {
		err = os.Rename(next.Name(), path)
	}
	if err != nil {
		_ = os.Remove(next.Name())
		return err //nolint:wrapcheck // The same.
	}
	folder, err := os.Open(filepath.Dir(path))
	if err != nil {
		return err //nolint:wrapcheck // The same.
	}
	defer func() { _ = folder.Close() }()
	return folder.Sync() //nolint:wrapcheck // The same.
}

func noProject() *protocol.Error {
	return protocol.NotFound("project", "There's no such project.")
}

// withoutPath leaves the path out of a system error, since it ends up in the log.
func withoutPath(err error) error {
	var path *fs.PathError
	var link *os.LinkError
	switch {
	case errors.As(err, &path):
		return path.Err
	case errors.As(err, &link):
		return link.Err
	default:
		return err
	}
}
