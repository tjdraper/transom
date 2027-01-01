package comparing

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"io"
	"io/fs"
	"os"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/go-git/go-git/v6/plumbing"
	"github.com/go-git/go-git/v6/plumbing/filemode"

	"github.com/tjdraper/transom/Runner/internal/conversions"
	"github.com/tjdraper/transom/Runner/internal/lastcommit"
)

const (
	// largestConverted is the largest file that's read whole, to find out whether Git would keep the same
	// bytes for it. Nobody edits a larger text that Git converts.
	largestConverted = 64 << 20

	// largestPointer is more than the few lines that Git LFS commits in place of a file.
	largestPointer = 1024
)

// read is what was found in a file that had to be read, for as long as neither it nor what Git has of it
// changes.
type read struct {
	modified time.Time
	size     int64
	id       plumbing.Hash
	differs  bool
}

// looksSame reports whether the file is as Git saw it when it put it in the index, without reading it.
func (r *repository) looksSame(info fs.FileInfo, file trackedFile) bool {
	// One that changed just as the index was written can have the same time and size all the same.
	isOlder := info.ModTime().Before(r.indexed)
	if file.nanoseconds == 0 {
		isOlder = info.ModTime().Unix() < r.indexed.Unix()
	}
	return isOlder && hasSameStamp(info, file)
}

func hasSameStamp(info fs.FileInfo, file trackedFile) bool {
	modified := info.ModTime()
	// Git keeps only these bits, and some programs that write an index leave the nanoseconds out.
	return uint32(info.Size()) == file.size && uint32(modified.Unix()) == file.seconds && //nolint:gosec // G115: the same.
		(file.nanoseconds == 0 || uint32(modified.Nanosecond()) == file.nanoseconds) //nolint:gosec // G115: it's under a billion.
}

// hasOtherKind is for a file that became a link, or a program, or stopped being one.
func (r *repository) hasOtherKind(info fs.FileInfo, file trackedFile) bool {
	if isLink := info.Mode()&fs.ModeSymlink != 0; isLink || file.mode == uint32(filemode.Symlink) {
		// Without links, Git writes where one leads to an ordinary file.
		return isLink != (file.mode == uint32(filemode.Symlink)) && r.hasLinks
	}
	return r.hasModes && (info.Mode()&0o100 != 0) != (file.mode == uint32(filemode.Executable))
}

// differs reads the file at path, which is at relative in the repository, and reports whether Git would
// have other bytes for it.
func (r *repository) differs(path, relative string, info fs.FileInfo, file trackedFile) bool {
	if info.Mode()&fs.ModeSymlink != 0 {
		target, err := os.Readlink(path)
		return err != nil || r.hash([]byte(target)) != file.id
	}
	attributes := conversions.Of(r.user, r.Repository, r.settings, relative)
	if filter := attributes.Filter(); filter == "lfs" {
		return r.differsFromPointer(path, info, file)
	} else if filter != "" || attributes.HasEncoding() {
		// Only running the filter would tell.
		return !hasSameStamp(info, file)
	}
	if attributes.IsConverted() && info.Size() <= largestConverted {
		data, err := readWhole(path)
		if err != nil {
			return true
		}
		return r.hash(attributes.TakenIn(data, func() []byte { return r.kept(file.id, largestConverted) })) != file.id
	}
	if file.size != 0 && uint32(info.Size()) != file.size { //nolint:gosec // G115: Git keeps only these bits.
		return true
	}
	hasher := plumbing.NewHasher(r.format, plumbing.BlobObject, info.Size())
	return !copyAll(hasher, path, info.Size()) || hasher.Sum() != file.id
}

// differsFromPointer does what Git LFS's own filter would: what's committed names the file's hash.
func (r *repository) differsFromPointer(path string, info fs.FileInfo, file trackedFile) bool {
	if info.Size() <= largestPointer {
		// It may not have been downloaded.
		if data, err := readWhole(path); err == nil && r.hash(data) == file.id {
			return false
		}
	}
	var id, size string
	for line := range strings.Lines(string(r.kept(file.id, largestPointer))) {
		switch name, value, _ := strings.Cut(strings.TrimSpace(line), " "); name {
		case "oid":
			id = strings.TrimPrefix(value, "sha256:")
		case "size":
			size = value
		}
	}
	if id == "" || size != strconv.FormatInt(info.Size(), 10) {
		return true
	}
	hasher := sha256.New()
	return !copyAll(hasher, path, info.Size()) || hex.EncodeToString(hasher.Sum(nil)) != id
}

func (r *repository) hash(data []byte) plumbing.Hash {
	hasher := plumbing.NewHasher(r.format, plumbing.BlobObject, int64(len(data)))
	_, _ = hasher.Write(data) // A hash takes everything written to it.
	return hasher.Sum()
}

// kept is what Git has of a file, or nothing when that can't be read.
func (r *repository) kept(id plumbing.Hash, atMost int64) []byte {
	objects, err := lastcommit.OpenObjects(r.Repository, r.settings)
	if err != nil {
		return nil
	}
	defer objects.Close()
	data, err := objects.File(id, atMost)
	if err != nil {
		return nil
	}
	return data
}

func readWhole(path string) ([]byte, error) {
	var data bytes.Buffer
	file, err := openFile(path)
	if err != nil {
		return nil, err
	}
	defer func() { _ = file.Close() }()
	if _, err := io.Copy(&data, io.LimitReader(file, largestConverted+1)); err != nil {
		return nil, err //nolint:wrapcheck // Only whether it failed matters.
	}
	return data.Bytes(), nil
}

// copyAll reports whether the file had exactly as many bytes as it should.
func copyAll(to io.Writer, path string, size int64) bool {
	file, err := openFile(path)
	if err != nil {
		return false
	}
	defer func() { _ = file.Close() }()
	count, err := io.Copy(to, io.LimitReader(file, size+1))
	return err == nil && count == size
}

// openFile never waits, even when a pipe has taken the file's place, and never follows a link that has.
func openFile(path string) (*os.File, error) {
	return os.OpenFile(path, os.O_RDONLY|syscall.O_NONBLOCK|syscall.O_NOFOLLOW, 0) //nolint:gosec,wrapcheck // G304: it's in the project, and only whether it failed matters.
}
