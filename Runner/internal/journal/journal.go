// Package journal keeps records in one file, so that each is there whole, or not at all, whenever the
// runner is killed or the power goes out.
package journal

import (
	"bufio"
	"encoding/binary"
	"errors"
	"fmt"
	"hash/crc32"
	"io"
	"io/fs"
	"math"
	"os"
	"path/filepath"
	"time"
)

const (
	headerSize = 8

	// spareAtLeast is how much can be added before the file is worth writing again.
	spareAtLeast = 8 << 20
)

var checksums = crc32.MakeTable(crc32.Castagnoli)

// Journal is open for adding records. Only one goroutine can use it at a time.
type Journal struct {
	path string
	file *os.File
	// size is how much of the file is whole records, and compact how much that was when it was last
	// written afresh.
	size, compact int64
	isBroken      bool
}

// Open reads every record, in the order they were added. A last one that was cut short is dropped,
// since whoever added it was never told it was kept. Anything worse is copied aside first, which
// isDamaged says.
func Open(path string, take func(record []byte) error) (opened *Journal, isDamaged bool, err error) {
	file, err := os.OpenFile(path, os.O_RDWR|os.O_CREATE, 0o600) //nolint:gosec // G304: the runner's own data folder.
	if err != nil {
		return nil, false, fmt.Errorf("opening a journal: %w", withoutPath(err))
	}
	j := &Journal{path: path, file: file}
	info, err := file.Stat()
	if err != nil {
		_ = file.Close()
		return nil, false, fmt.Errorf("opening a journal: %w", withoutPath(err))
	}
	isTorn, err := j.read(info.Size(), take)
	if err != nil {
		_ = file.Close()
		return nil, false, err
	}
	if j.size < info.Size() {
		if isDamaged = !isTorn; isDamaged {
			err = j.SetAside()
		}
		if err == nil {
			err = file.Truncate(j.size)
		}
		if err != nil {
			_ = file.Close()
			return nil, isDamaged, fmt.Errorf("repairing a journal: %w", withoutPath(err))
		}
	}
	return j, isDamaged, nil
}

// read stops at the first record that isn't whole, and reports whether that's only the last one, cut
// short.
func (j *Journal) read(size int64, take func([]byte) error) (isTorn bool, err error) {
	reader := bufio.NewReaderSize(j.file, 1<<20)
	header := make([]byte, headerSize)
	for {
		if _, err := io.ReadFull(reader, header); err != nil {
			return true, nil //nolint:nilerr // There's no more, or only part of a header.
		}
		length := int64(binary.BigEndian.Uint32(header))
		end := j.size + headerSize + length
		if end > size {
			return true, nil
		}
		record := make([]byte, length)
		if _, err := io.ReadFull(reader, record); err != nil {
			return false, fmt.Errorf("reading a journal: %w", withoutPath(err))
		}
		if crc32.Checksum(record, checksums) != binary.BigEndian.Uint32(header[4:]) || length == 0 {
			return end == size, nil
		}
		if err := take(record); err != nil {
			// It's whole, so it's something this build can't read.
			return false, nil //nolint:nilerr // The caller hears that it's damaged, and it's set aside.
		}
		j.size = end
	}
}

// SetAside copies the file, for when a record that's whole turns out to be of no use.
func (j *Journal) SetAside() error {
	from, err := os.Open(j.path)
	if err != nil {
		return err //nolint:wrapcheck // The caller says what failed.
	}
	defer func() { _ = from.Close() }()
	aside, err := os.OpenFile(fmt.Sprintf("%s.damaged-%d", j.path, time.Now().UnixNano()), os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600)
	if err != nil {
		return err //nolint:wrapcheck // The same.
	}
	_, err = io.Copy(aside, from)
	if err == nil {
		err = aside.Sync()
	}
	return errors.Join(err, aside.Close())
}

// Add adds a record. With isFlushed, it survives a power cut once this returns, and so does every
// record before it. Without, it survives only the runner being killed. When it fails, the record isn't
// there.
func (j *Journal) Add(record []byte, isFlushed bool) error {
	if j.isBroken {
		return errors.New("the journal has to be written afresh")
	}
	if len(record) > math.MaxUint32 {
		return errors.New("a record is too large for a journal")
	}
	framed := frame(record)
	_, err := j.file.WriteAt(framed, j.size)
	if err == nil && isFlushed {
		err = j.file.Sync()
	}
	if err != nil {
		// After a failed flush, there's no telling which of the file's pages were kept.
		j.isBroken = true
		if truncated := j.file.Truncate(j.size); truncated == nil && !isFlushed {
			j.isBroken = false
		}
		return fmt.Errorf("adding to a journal: %w", withoutPath(err))
	}
	j.size += int64(len(framed))
	return nil
}

// Flush has every record so far survive a power cut.
func (j *Journal) Flush() error {
	if err := j.file.Sync(); err != nil {
		return fmt.Errorf("flushing a journal: %w", withoutPath(err))
	}
	return nil
}

func frame(record []byte) []byte {
	framed := make([]byte, headerSize, headerSize+len(record))
	binary.BigEndian.PutUint32(framed, uint32(len(record))) //nolint:gosec // G115: whoever adds a record compared it.
	binary.BigEndian.PutUint32(framed[4:], crc32.Checksum(record, checksums))
	return append(framed, record...)
}

// IsBroken is whether nothing can be added until the journal is written afresh.
func (j *Journal) IsBroken() bool {
	return j.isBroken
}

// IsDueAfresh is whether most of the file is likely to be records that later ones replaced, or it
// can't be added to.
func (j *Journal) IsDueAfresh() bool {
	return j.isBroken || j.size-j.compact > max(spareAtLeast, 2*j.compact)
}

// WriteAfresh replaces everything with the records that write adds. Either the old file or the new one
// is there, even if the power goes out.
func (j *Journal) WriteAfresh(write func(add func(record []byte) error) error) error {
	next, err := os.CreateTemp(filepath.Dir(j.path), filepath.Base(j.path)+"-*")
	if err != nil {
		return fmt.Errorf("writing a journal afresh: %w", withoutPath(err))
	}
	buffered := bufio.NewWriterSize(next, 1<<20)
	size := int64(0)
	err = write(func(record []byte) error {
		if len(record) > math.MaxUint32 {
			return errors.New("a record is too large for a journal")
		}
		written, err := buffered.Write(frame(record))
		size += int64(written)
		return err //nolint:wrapcheck // It's wrapped below.
	})
	for _, step := range []func() error{
		buffered.Flush, next.Sync,
		func() error { return os.Rename(next.Name(), j.path) },
	} {
		if err == nil {
			err = step()
		}
	}
	if err != nil {
		_ = next.Close()
		_ = os.Remove(next.Name())
		return fmt.Errorf("writing a journal afresh: %w", withoutPath(err))
	}
	_ = j.file.Close()
	j.file, j.size, j.compact, j.isBroken = next, size, size, false
	folder, err := os.Open(filepath.Dir(j.path))
	if err == nil {
		err = errors.Join(folder.Sync(), folder.Close())
	}
	if err != nil {
		// A power cut could bring the old file back, without what's added from now on.
		j.isBroken = true
		return fmt.Errorf("writing a journal afresh: %w", withoutPath(err))
	}
	return nil
}

// Close closes the file.
func (j *Journal) Close() error {
	if err := j.file.Close(); err != nil {
		return fmt.Errorf("closing a journal: %w", withoutPath(err))
	}
	return nil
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
