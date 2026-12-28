package watching

/*
#cgo LDFLAGS: -framework CoreServices
#include <stdlib.h>
#include "fsevents_darwin.h"
*/
import "C"

import (
	"errors"
	"os"
	"path/filepath"
	"runtime/cgo"
	"sync"
	"unsafe"

	"github.com/tjdraper/transom/Runner/internal/ignoring"
)

// gathers is how long, in seconds, FSEvents gathers changes after the first, which it tells of at once.
const gathers = 0.1

const (
	lostTrack = C.kFSEventStreamEventFlagMustScanSubDirs | C.kFSEventStreamEventFlagUserDropped |
		C.kFSEventStreamEventFlagKernelDropped | C.kFSEventStreamEventFlagEventIdsWrapped
	rootMoved = C.kFSEventStreamEventFlagRootChanged
)

// tree is one project's stream. FSEvents takes in everything below a folder, so what's ignored is
// dropped here, as soon as it's heard. Only FSEvents' own queue uses it.
type tree struct {
	root  string
	rules *ignoring.Finder
	tell  func(TreeChange)
	known map[string]*knownFolder
}

type knownFolder struct {
	rules *ignoring.Rules
	stamp string
	// heard is whether anything has changed in it.
	heard bool
}

// Tree watches the project at root, apart from what's ignored in it, until stop is called. The root
// has to be spelled as the file system spells it, with no links. It calls tell from one goroutine at
// a time, which mustn't wait or call stop.
func (w *Watcher) Tree(root string, rules *ignoring.Finder, tell func(TreeChange)) (stop func(), err error) {
	if _, err := os.Stat(root); err != nil {
		return nil, errGone
	}
	handle := cgo.NewHandle(&tree{root: root, rules: rules, tell: tell, known: map[string]*knownFolder{}})
	path := C.CString(root)
	defer C.free(unsafe.Pointer(path))
	watch := C.transom_watch_tree(path, gathers, C.uintptr_t(handle))
	if watch == nil {
		handle.Delete()
		return nil, errors.New("FSEvents refused to watch a project")
	}
	w.countTrees(1)
	return sync.OnceFunc(func() {
		defer w.countTrees(-1)
		C.transom_stop_watching_tree(watch)
		handle.Delete()
	}), nil
}

//export transomTreeChanged
func transomTreeChanged(handle C.uintptr_t, count C.size_t, paths **C.char, flags *C.uint32_t) {
	watched, ok := cgo.Handle(handle).Value().(*tree)
	if !ok {
		return
	}
	names, states := unsafe.Slice(paths, count), unsafe.Slice(flags, count)
	for i, name := range names {
		watched.take(filepath.Clean(C.GoString(name)), uint32(states[i]))
	}
}

func (t *tree) take(folder string, flags uint32) {
	if flags&rootMoved != 0 {
		// It's also sent when a folder above is replaced by one that has the same path.
		if _, err := os.Stat(t.root); err != nil {
			t.tell(TreeChange{Event: RootGone, Folder: t.root})
			return
		}
		folder, flags = t.root, lostTrack
	}
	if flags&lostTrack != 0 {
		if !IsWithin(t.root, folder) {
			folder = t.root
		}
		if t.isIgnored(folder) {
			return
		}
		t.forget(folder)
		t.tell(TreeChange{Event: RulesChanged, Folder: folder})
		t.tell(TreeChange{Event: Below, Folder: folder})
		return
	}
	if !IsWithin(t.root, folder) || t.isIgnored(folder) {
		return
	}
	// The first time, there's no telling whether its rules are what just changed.
	if before := t.known[folder]; !before.heard || before.stamp != ignoring.Stamp(folder) {
		t.forget(folder)
		if t.isIgnored(folder) {
			return
		}
		t.known[folder].heard = true
		t.tell(TreeChange{Event: RulesChanged, Folder: folder})
	}
	t.tell(TreeChange{Event: InFolder, Folder: folder})
}

func (t *tree) isIgnored(folder string) bool {
	return t.rulesOf(folder).IgnoresEverything()
}

// rulesOf remembers the rules of folders that aren't ignored, and of the topmost ones that are.
// Nothing below those is looked at on disk, since a package install changes thousands of them.
func (t *tree) rulesOf(folder string) *ignoring.Rules {
	if known := t.known[folder]; known != nil {
		return known.rules
	}
	if folder == t.root {
		stamp := ignoring.Stamp(folder)
		return t.remember(folder, t.rules.For(folder), stamp)
	}
	above, name := t.rulesOf(filepath.Dir(folder)), filepath.Base(folder)
	if above.IgnoresEverything() {
		return above
	}
	stamp := ""
	if !above.Ignores(name, true) {
		// Taken before the rules are read, so a change meanwhile isn't missed.
		stamp = ignoring.Stamp(folder)
	}
	return t.remember(folder, above.Below(name), stamp)
}

func (t *tree) remember(folder string, rules *ignoring.Rules, stamp string) *ignoring.Rules {
	t.known[folder] = &knownFolder{rules: rules, stamp: stamp}
	return rules
}

func (t *tree) forget(folder string) {
	for known := range t.known {
		if IsWithin(folder, known) {
			delete(t.known, known)
		}
	}
}
