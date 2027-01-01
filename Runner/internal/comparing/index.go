package comparing

import (
	"bytes"
	"encoding/binary"
	"errors"
	"strconv"
	"strings"

	"github.com/go-git/go-git/v6/plumbing"
)

var errIndex = errors.New("the index can't be read")

// gitIndex is what Git's index has: https://git-scm.com/docs/gitformat-index
type gitIndex struct {
	top *tracked
	// known has the folders that the index knows the hash of, which is nil when it has none of them.
	known *knownFolder
}

// knownFolder is a folder whose files Git had as a commit has them, when it last looked.
type knownFolder struct {
	id      plumbing.Hash
	isValid bool
	folders map[string]*knownFolder
}

// What the flags of a file in the index mean.
const (
	isAssumed    = 1 << 15
	isExtended   = 1 << 14
	stages       = 3 << 12
	nameLength   = 0xFFF
	skipWorktree = 1 << 14
)

// headerOf is a file's own part of the index before its hash, in bytes.
const headerOf = 40

// readIndex reads what's in the index of a repository whose hashes take idSize bytes. An index that's
// split in two, which Git makes only when told to, can't be read.
func readIndex(data []byte, idSize int) (*gitIndex, error) {
	if len(data) < 12+idSize || string(data[:4]) != "DIRC" {
		return nil, errIndex
	}
	version, count := binary.BigEndian.Uint32(data[4:]), binary.BigEndian.Uint32(data[8:])
	if version < 2 || version > 4 {
		return nil, errIndex
	}
	// The last bytes are a hash of the rest. Git replaces the file whole, so it isn't checked.
	rest := data[12 : len(data)-idSize]
	index := &gitIndex{top: &tracked{}}
	name := []byte{}
	var inFolder *tracked
	folder := ""
	for range count {
		var file trackedFile
		var err error
		if rest, name, file, err = readFile(rest, name, version, idSize); err != nil {
			return nil, err
		}
		above, last, ok := splitPath(string(name))
		if !ok {
			return nil, errIndex
		}
		// They're in order, so the next is often in the same folder.
		if inFolder == nil || above != folder {
			inFolder, folder = index.top.make(above), above
		}
		if before, isThere := inFolder.files[last]; isThere {
			// Each side of a conflict has one.
			file.isUnmerged = file.isUnmerged || before.isUnmerged
		}
		inFolder.put(last, file)
	}
	for len(rest) >= 8 {
		name, size := string(rest[:4]), int(binary.BigEndian.Uint32(rest[4:]))
		if size > len(rest)-8 {
			return nil, errIndex
		}
		body := rest[8 : 8+size]
		rest = rest[8+size:]
		switch {
		case name == "TREE":
			// Without it, every folder of the commit is read.
			if known, left, err := readKnown(body, idSize, 0); err == nil && len(left) == 0 {
				index.known = known
			}
		case name[0] < 'A' || name[0] > 'Z':
			// It can't be understood without this.
			if name != "sdir" {
				return nil, errIndex
			}
		}
	}
	return index, nil
}

func readFile(rest, before []byte, version uint32, idSize int) (after, name []byte, file trackedFile, err error) {
	fixed := headerOf + idSize + 2
	if len(rest) < fixed {
		return nil, nil, file, errIndex
	}
	number := func(at int) uint32 { return binary.BigEndian.Uint32(rest[at:]) }
	file = trackedFile{
		isInIndex: true, seconds: number(8), nanoseconds: number(12), mode: number(24), size: number(36),
	}
	file.id, _ = plumbing.FromBytes(rest[headerOf : headerOf+idSize])
	flags := binary.BigEndian.Uint16(rest[fixed-2:])
	file.isUnmerged = flags&stages != 0
	file.isLeftAlone = flags&isAssumed != 0
	if flags&isExtended != 0 {
		if version < 3 || len(rest) < fixed+2 {
			return nil, nil, file, errIndex
		}
		file.isLeftOut = binary.BigEndian.Uint16(rest[fixed:])&skipWorktree != 0
		fixed += 2
	}
	after = rest[fixed:]
	if version == 4 {
		return readShortened(after, before, file)
	}
	length := int(flags & nameLength)
	if length == nameLength {
		length = bytes.IndexByte(after, 0)
	}
	// It ends with one to eight zeros, which make its size a multiple of eight.
	padded := (fixed+length+8)&^7 - fixed
	if length < 0 || padded > len(after) {
		return nil, nil, file, errIndex
	}
	return after[padded:], after[:length], file, nil
}

// readShortened reads a name that leaves out what it shares with the one before.
func readShortened(after, before []byte, file trackedFile) (rest, name []byte, _ trackedFile, err error) {
	dropped := 0
	for i := 0; ; i++ {
		if i >= len(after) || i > 8 {
			return nil, nil, file, errIndex
		}
		if i > 0 {
			dropped++
		}
		dropped = dropped<<7 | int(after[i]&0x7F)
		if after[i]&0x80 == 0 {
			after = after[i+1:]
			break
		}
	}
	length := bytes.IndexByte(after, 0)
	if length < 0 || dropped < 0 || dropped > len(before) {
		return nil, nil, file, errIndex
	}
	kept := before[:len(before)-dropped]
	return after[length+1:], append(kept[:len(kept):len(kept)], after[:length]...), file, nil
}

// splitPath gives the folder that a path in a repository is in, and its name there. It refuses what
// would lead out of the repository, or into Git's own folder.
func splitPath(path string) (folder, name string, ok bool) {
	// A folder that's left out of a sparse checkout is one file, and ends with a slash.
	path = strings.TrimSuffix(path, "/")
	for part := range strings.SplitSeq(path, "/") {
		if !isName(part) {
			return "", "", false
		}
	}
	if last := strings.LastIndexByte(path, '/'); last >= 0 {
		return path[:last], path[last+1:], true
	}
	return "", path, true
}

func isName(name string) bool {
	return name != "" && name != "." && name != ".." && !strings.EqualFold(name, ".git") && !strings.ContainsAny(name, "/\x00")
}

// knownAtMost is deeper than any path a system takes.
const knownAtMost = 4096

func readKnown(body []byte, idSize, depth int) (*knownFolder, []byte, error) {
	known, rest, _, err := readKnownNamed(body, idSize, depth)
	return known, rest, err
}

// readKnownNamed reads one folder and those in it, which follow it.
func readKnownNamed(body []byte, idSize, depth int) (known *knownFolder, rest []byte, name string, err error) {
	named, rest, hasName := bytes.Cut(body, []byte{0})
	line, rest, hasLine := bytes.Cut(rest, []byte{'\n'})
	files, folders, hasBoth := strings.Cut(string(line), " ")
	fileCount, fileErr := strconv.Atoi(files)
	folderCount, folderErr := strconv.Atoi(folders)
	if !hasName || !hasLine || !hasBoth || fileErr != nil || folderErr != nil || depth > knownAtMost {
		return nil, nil, "", errIndex
	}
	known = &knownFolder{folders: map[string]*knownFolder{}}
	// It's negative once something in the folder has changed.
	if fileCount >= 0 {
		if len(rest) < idSize {
			return nil, nil, "", errIndex
		}
		known.isValid = true
		known.id, _ = plumbing.FromBytes(rest[:idSize])
		rest = rest[idSize:]
	}
	for range folderCount {
		var below *knownFolder
		var belowName string
		if below, rest, belowName, err = readKnownNamed(rest, idSize, depth+1); err != nil {
			return nil, nil, "", err
		}
		known.folders[belowName] = below
	}
	return known, rest, string(named), nil
}
