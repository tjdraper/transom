package textsearch

import (
	"bytes"
	"context"
	"errors"
	"io"
	"io/fs"
	"os"
	"sync"
	"syscall"
	"unicode/utf8"

	"github.com/tjdraper/transom/Runner/internal/documents"
	"github.com/tjdraper/transom/Runner/internal/files"
	"github.com/tjdraper/transom/Runner/internal/textencoding"
)

const (
	// A file is told from one that isn't text by its beginning, so that images aren't read whole.
	beginning = 32 << 10

	// Files over large are read one at a time, so a few of them can't take all the memory.
	large = 8 << 20

	// searchedAtMost is how large a file can be. Searching reads all of one at once.
	searchedAtMost = 256 << 20

	// readTries is for a file that's written while it's read.
	readTries = 3
)

// contents is a file's text, and the bytes it was read from.
type contents struct {
	text     []byte
	revision string
}

// reader reads files to search.
type reader struct {
	pattern *pattern
	// encodings are of the files that aren't read as their bytes suggest.
	encodings map[string]documents.Encoding
	largeOnes sync.Mutex
}

var buffers = sync.Pool{New: func() any { return new([]byte) }}

// search reads a file and looks in it, unless it isn't text, or can't have a match in it.
func (r *reader) search(ctx context.Context, path string, look func(contents) found) (found, bool) {
	buffer, ok := buffers.Get().(*[]byte)
	if !ok {
		return found{}, false
	}
	defer func() {
		if cap(*buffer) <= large {
			buffers.Put(buffer)
		}
	}()
	file, err := os.OpenFile(path, os.O_RDONLY|syscall.O_NONBLOCK|syscall.O_NOFOLLOW, 0) //nolint:gosec // G304: it was found in the project.
	if err != nil {
		return found{}, false
	}
	defer func() { _ = file.Close() }()
	for try := 1; ctx.Err() == nil; try++ {
		before, err := file.Stat()
		if err != nil || !before.Mode().IsRegular() || before.Size() > searchedAtMost {
			return found{}, false
		}
		if before.Size() > large {
			r.largeOnes.Lock()
			result, isDone := r.readAndLook(file, path, before, buffer, look, try)
			r.largeOnes.Unlock()
			if isDone {
				return result, len(result.matches) > 0
			}
			continue
		}
		if result, isDone := r.readAndLook(file, path, before, buffer, look, try); isDone {
			return result, len(result.matches) > 0
		}
	}
	return found{}, false
}

// readAndLook reports false when the file changed meanwhile, so what was found may never have been in it.
func (r *reader) readAndLook(
	file *os.File, path string, before fs.FileInfo, buffer *[]byte, look func(contents) found, try int,
) (result found, isDone bool) {
	data, isText := readText(file, before.Size(), buffer)
	if !isText {
		return found{}, true
	}
	revision := files.RevisionOf(before)
	text, encoding, isText := r.decode(data, path, revision)
	if !isText {
		return found{}, true
	}
	result = look(contents{text: text, revision: documents.RevisionOf(revision, encoding)})
	if len(result.matches) == 0 {
		return result, true
	}
	after, err := file.Stat()
	if err != nil {
		return found{}, true
	}
	return result, files.RevisionOf(after) == revision || try == readTries
}

// readText reads a whole file, and gives up on one that can't be text before making room for all of it.
func readText(file *os.File, size int64, buffer *[]byte) ([]byte, bool) {
	makeRoom(buffer, 0, min(size, beginning))
	first, err := file.ReadAt((*buffer)[:min(size, beginning)], 0)
	if err != nil && !errors.Is(err, io.EOF) {
		return nil, false
	}
	data := (*buffer)[:first]
	if !isUTF16(data) && bytes.IndexByte(data, 0) >= 0 {
		return nil, false
	}
	if first < beginning || int64(first) == size {
		return data, true
	}
	makeRoom(buffer, first, size)
	rest, err := file.ReadAt((*buffer)[first:size], int64(first))
	if err != nil && !errors.Is(err, io.EOF) {
		return nil, false
	}
	return (*buffer)[:first+rest], true
}

func makeRoom(buffer *[]byte, used int, size int64) {
	if int64(cap(*buffer)) < size {
		larger := make([]byte, max(size+size/4, beginning))
		copy(larger, (*buffer)[:used])
		*buffer = larger
	}
	*buffer = (*buffer)[:cap(*buffer)]
}

func isUTF16(data []byte) bool {
	return bytes.HasPrefix(data, []byte{0xFF, 0xFE}) || bytes.HasPrefix(data, []byte{0xFE, 0xFF})
}

// decode gives the text as a document would have it, since a match's place counts in that. It reports
// false for a file without what every match needs, which most are, and does no more than it has to.
func (r *reader) decode(data []byte, path, revision string) (text []byte, encoding string, ok bool) {
	known, isKnown := r.encodings[path]
	isKnown = isKnown && (known.IsChosen || known.Revision == revision)
	if needed := r.pattern.needed; needed != nil && !isUTF16(data) {
		// ASCII is the same bytes in all the other encodings.
		if needed.in(data).next(0) < 0 && (isASCII(needed.text) || (!isKnown && utf8.Valid(data))) {
			return nil, "", false
		}
	}
	if isKnown {
		if decoded, isText := textencoding.DecodeBytesAs(data, known.Name); isText {
			return []byte(decoded), known.Name, true
		}
	}
	if !bytes.HasPrefix(data, []byte{0xEF, 0xBB, 0xBF}) && utf8.Valid(data) {
		return data, textencoding.UTF8, bytes.IndexByte(data, 0) < 0
	}
	decoded, encoding, isText := textencoding.DecodeBytes(data)
	return []byte(decoded), encoding, isText
}
