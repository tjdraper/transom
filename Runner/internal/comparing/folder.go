package comparing

import (
	"context"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"syscall"

	"github.com/tjdraper/transom/Runner/internal/files"
	"github.com/tjdraper/transom/Runner/internal/ignoring"
	"github.com/tjdraper/transom/Runner/internal/walking"
)

// folder is one of a project's folders that isn't ignored, or that Git has files in all the same.
type folder struct {
	above *folder
	name  string
	path  string
	info  fs.FileInfo
	// rules are nil until they're read, and when they have to be read again.
	rules *ignoring.Rules
	// stamp changes when other rules apply to what's in it.
	stamp string

	// holding is the repository its files are in, if any. repository is the same one, unless it can't be
	// read.
	holding, repository *repository
	tracked             *tracked
	// isTop is whether it's a repository's own folder, and not the one above's. A repository inside another
	// is one of that one's files, too.
	isTop bool

	folders map[string]*folder
	// marks are those of the files directly in it, by their names on disk.
	marks map[string]Mark
	// isMissingFiles is whether something that was committed is gone from it.
	isMissingFiles bool
	// reads are what was found in the files that had to be read.
	reads map[string]read
	// total is the strongest mark in it, at any depth.
	total Mark
}

// seen is something on disk that Git has nothing of by that name, as far as is known yet.
type seen struct {
	name string
	info fs.FileInfo
}

// reading is one folder to read. With isWhole, so is everything below it, and with isAnew, nothing is
// kept of what was found before.
type reading struct {
	folder  *folder
	isWhole bool
	isAnew  bool
}

// read compares what's directly in a folder, and gives the folders to read next.
func (p *project) read(ctx context.Context, asked reading) []reading {
	f := asked.folder
	stamp, stampBefore, heldBefore := stampOfRules(f.path), f.stamp, f.holding
	f.stamp = stamp
	p.enter(f)
	if stampBefore != "" && (stampBefore != stamp || heldBefore != f.holding) {
		asked.isWhole, asked.isAnew = true, true
		f.rules = nil
	}
	if f.rules == nil {
		// They're read after the stamp is taken, so a change meanwhile still looks like one.
		f.rules = p.rulesFor(f)
	}
	if asked.isAnew {
		f.reads = nil
	}
	before, readsBefore := f.folders, f.reads
	f.folders, f.marks, f.reads, f.isMissingFiles = nil, nil, nil, false
	if f.isUninitialized() {
		return nil
	}
	if f.rules.IgnoresEverything() {
		return f.readIgnored(before, readsBefore, asked)
	}
	entries, err := walking.Entries(ctx, p.access, f.path)
	if err != nil {
		// It's gone, which the folder above says too, or nobody can read it.
		return nil
	}
	var more []reading
	var others []seen
	found := map[string]bool{}
	for _, entry := range entries {
		name := entry.Name()
		if name == ".git" || files.IsPartial(name) {
			continue
		}
		info, err := entry.Info()
		if err != nil {
			continue
		}
		found[name] = true
		if f.take(name, name, info, readsBefore) {
			if info.IsDir() {
				more = append(more, f.enter(name, name, info, before, asked)...)
			}
			continue
		}
		others = append(others, seen{name: name, info: info})
	}
	others = f.takeRespelled(found, others, func(name, onDisk string, info fs.FileInfo) {
		f.take(name, onDisk, info, readsBefore)
		if info.IsDir() {
			more = append(more, f.enter(name, onDisk, info, before, asked)...)
		}
	})
	for _, other := range others {
		isFolder := other.info.IsDir()
		if f.rules.Ignores(other.name, isFolder) {
			continue
		}
		switch {
		case isFolder:
			more = append(more, f.enter(other.name, other.name, other.info, before, asked)...)
		case f.repository != nil && isFile(other.info):
			f.mark(other.name, New)
		}
	}
	return more
}

// isFile is for what Git keeps. It passes over a socket or a pipe.
func isFile(info fs.FileInfo) bool {
	return info.Mode().IsRegular() || info.Mode()&fs.ModeSymlink != 0
}

// isUninitialized is for the empty folder of a submodule that hasn't been fetched.
func (f *folder) isUninitialized() bool {
	return !f.isTop && f.above != nil && f.asSubmodule() != nil
}

// asSubmodule is what the repository above has of the folder, when it's a submodule there.
func (f *folder) asSubmodule() *trackedFile {
	if f.above == nil {
		return nil
	}
	if file, found := f.above.tracked.file(f.name); found && file.isSubmodule() {
		return &file
	}
	return nil
}

// readIgnored looks only for the files that Git has in an ignored folder, which can hold hundreds of
// thousands of others.
func (f *folder) readIgnored(before map[string]*folder, readsBefore map[string]read, asked reading) []reading {
	if f.tracked == nil {
		return nil
	}
	var more []reading
	look := func(name string) {
		info, err := os.Lstat(filepath.Join(f.path, name))
		if err == nil && f.take(name, name, info, readsBefore) && info.IsDir() {
			more = append(more, f.enter(name, name, info, before, asked)...)
		} else if err != nil {
			f.miss(name)
		}
	}
	for name := range f.tracked.files {
		look(name)
	}
	for name := range f.tracked.folders {
		look(name)
	}
	return more
}

// enter makes the folder in this one that Git has as name, or keeps the one from before.
func (f *folder) enter(name, onDisk string, info fs.FileInfo, before map[string]*folder, asked reading) []reading {
	below := before[onDisk]
	isKept := below != nil && os.SameFile(below.info, info)
	if !isKept {
		below = &folder{above: f, name: name, path: filepath.Join(f.path, onDisk)}
	} else if asked.isWhole {
		below.rules = nil
	}
	below.name, below.info = name, info
	if f.folders == nil {
		f.folders = map[string]*folder{}
	}
	f.folders[onDisk] = below
	if isKept && !asked.isWhole {
		return nil
	}
	return []reading{{folder: below, isWhole: true, isAnew: asked.isAnew}}
}

// take compares something on disk with what Git has by that name, and reports whether it has anything.
func (f *folder) take(name, onDisk string, info fs.FileInfo, readsBefore map[string]read) bool {
	file, isFileToGit := f.tracked.file(name)
	isFolderToGit := f.tracked.below(name) != nil
	switch {
	case info.IsDir():
		if isFileToGit && !file.isSubmodule() && file.isMissed() {
			f.isMissingFiles = true
		}
		return isFolderToGit || (isFileToGit && file.isSubmodule())
	case isFolderToGit && f.tracked.below(name).wasCommitted():
		f.isMissingFiles = true
	}
	if !isFileToGit {
		return false
	}
	if !isFile(info) {
		f.miss(name)
		return true
	}
	f.mark(onDisk, f.compare(onDisk, info, file, readsBefore))
	return true
}

func (f *folder) mark(name string, mark Mark) {
	if mark == None {
		return
	}
	if f.marks == nil {
		f.marks = map[string]Mark{}
	}
	f.marks[name] = mark
}

func (f *folder) miss(name string) {
	if file, isThere := f.tracked.file(name); isThere && file.isMissed() {
		f.isMissingFiles = true
	}
	if f.tracked.below(name).wasCommitted() {
		f.isMissingFiles = true
	}
}

func (f *folder) compare(onDisk string, info fs.FileInfo, file trackedFile, readsBefore map[string]read) Mark {
	switch {
	case !file.isInIndex:
		// Git was told to forget it, and it's still here.
		return Changed
	case file.staged != None, file.isLeftAlone, file.isLeftOut:
		return file.staged
	case file.isSubmodule(), f.repository.hasOtherKind(info, file):
		return Changed
	case f.repository.looksSame(info, file):
		return None
	}
	found, isRead := readsBefore[onDisk]
	if !isRead || found.size != info.Size() || !found.modified.Equal(info.ModTime()) || found.id != file.id {
		path := filepath.Join(f.path, onDisk)
		found = read{
			size: info.Size(), modified: info.ModTime(), id: file.id,
			differs: f.repository.differs(path, f.repository.relative(path), info, file),
		}
	}
	if f.reads == nil {
		f.reads = map[string]read{}
	}
	f.reads[onDisk] = found
	if found.differs {
		return Changed
	}
	return None
}

// takeRespelled finds the files and folders that Git has and that weren't found by their names. A Mac's
// disk takes names that differ in case, or in how an accent is written, for the same. The rest are gone.
func (f *folder) takeRespelled(found map[string]bool, others []seen, take func(name, onDisk string, info fs.FileInfo)) []seen {
	if f.tracked == nil {
		return others
	}
	look := func(name string) {
		if found[name] {
			return
		}
		if len(others) > 0 {
			if info, err := os.Lstat(filepath.Join(f.path, name)); err == nil {
				for i, other := range others {
					if os.SameFile(info, other.info) {
						others = append(others[:i:i], others[i+1:]...)
						found[name] = true
						take(name, other.name, other.info)
						return
					}
				}
			}
		}
		f.miss(name)
	}
	for name := range f.tracked.files {
		look(name)
	}
	for name := range f.tracked.folders {
		look(name)
	}
	return others
}

// sum works out the folder's own mark from those in it, which have to be right already.
func (f *folder) sum() {
	f.total = None
	if f.isMissingFiles {
		f.total = Changed
	}
	for _, mark := range f.marks {
		f.total = max(f.total, mark)
	}
	for _, below := range f.folders {
		f.total = max(f.total, below.total)
	}
	if !f.isTop || f.above == nil || f.above.repository == nil {
		return
	}
	submodule := f.asSubmodule()
	switch {
	case submodule == nil:
		// The repository above would take in all of it as one new thing.
		if f.above.tracked.below(f.name) == nil {
			f.total = max(f.total, New)
		}
	case submodule.isLeftAlone:
	case f.repository != nil && f.repository.head != submodule.id.String():
		f.total = Changed
	default:
		f.total = max(f.total, submodule.staged)
	}
}

// stampOfRules changes when something else may be ignored or converted in a folder, or when it becomes
// another repository's.
func stampOfRules(path string) string {
	stamp := ignoring.Stamp(path) + stampOf(filepath.Join(path, ".gitattributes"))
	if info, err := os.Lstat(filepath.Join(path, ".git")); err == nil {
		if system, ok := info.Sys().(*syscall.Stat_t); ok {
			stamp += fmt.Sprint(system.Ino)
		}
	}
	return stamp
}
